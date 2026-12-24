# Gate —where everything lives

Gate is a standalone product now: it no longer shares an identity with the
project it grew out of. This page is the map for whoever picks it up next.

## Source

| What | Where |
| --- | --- |
| Repository | `https://github.com/skykov/gate` (branch `main`) |
| Local checkout | `D:\DSH_Desktop_Work\gate-src` |
| Windows engine crates | `crates/gate-*` (crate names are internal; the shipped binaries are `gate-*`) |
| Flutter front end | `apps/gate_gui` (Dart package name `gate`) |
| Android application id | `xyz.gate.vpn` |
| iOS / macOS bundles | `xyz.gate.vpn` |

## Current maintainer takeover baseline — 2026-12-22

This section is the current navigation and checkpoint for the maintainer who
continues Gate work. Use the repository and exact-candidate CI as authority;
the archived conversation is background only. The detailed subsystem contracts
and release procedures remain in the documents linked below.

### First actions

1. Read `CONTRIBUTING.md`, `docs/README.md` and the relevant subsystem guide.
   The docs index identifies current contracts, historical validation records,
   and release procedures.
2. Before editing, run `git status --short --branch` and `git rev-parse HEAD`.
   At takeover the branch was `gate-release`, HEAD
   `462c19d4a3d15d9bae025fe27435181bb4bf097b` (version 1.0.90), with 25
   pre-existing modified files (77 insertions, 1 deletion). Preserve those
   changes until their owner or intent is established.
3. Scope each change to the owning module and its direct tests; record exact
   commands, candidate commit, environment, results and any `not_run` coverage.
   Static tests and historical reports do not prove current runtime behavior.
4. For this fork, use `.github/workflows/gate-build.yml` and the Building /
   Publishing sections below; `docs/RELEASE.md` also contains older upstream
   release material. Always specify `-R skykov/gate` for its builds and
   `skykov/gate-dist` for distribution; do not assume the local `origin` is the
   maintained fork. Select the reviewed ref explicitly rather than copying an
   old version/ref example. Back up live `latest.json` and `notes/index.html`
   under `/srv/gate-backups/` before deployment, keep old release assets intact,
   and verify public bytes afterward. Keep manifest `schema_version: 1` with
   additive-only compatible fields and non-forced updates for older clients.

### Architecture and feature entry points

| Area | Start here | Contract / evidence |
| --- | --- | --- |
| Product, platforms and user features | `README.md:67-79,119-140,184-220` | Product overview and traffic-flow diagram |
| GUI startup and page shell | `apps/gate_gui/lib/main.dart:13-61`; `apps/gate_gui/lib/screens/` | `apps/gate_gui/README.md` for native UI and navigation conventions |
| UI-to-native control API | `apps/gate_gui/lib/services/engine_client.dart`; `apps/gate_gui/lib/services/` | `docs/IMPLEMENTATION.md:158-172` and `docs/CONTINUOUS_CONNECTION.md` |
| Desktop Engine/control plane | `crates/gate-engine/src/lib.rs:1-6` | Versioned requests, serialized mutations and non-secret profile persistence |
| Shared product domains | `crates/gate-core/src/lib.rs:1-26` | Config, diagnostics, identity, routing, scenarios, storage, updates and VPN Gate |
| Transport/data plane | `crates/gate-transport/`, `crates/gate-openvpn/` | `docs/README.md` technical-reference index; chain details in `docs/CHAIN_PROXY.md` |
| Privileged desktop operations | `crates/gate-agent/src/lib.rs:1-21` | `docs/RELIABILITY_TESTING.md`; Agent owns narrow OS-level changes |
| Android VPN process | `crates/gate-android/src/lib.rs:3-10`; `apps/gate_gui/android/` | Android hosts Rust in isolated `:vpn`; see platform validation in docs index |
| VPN Gate chain exit | `crates/gate-core/src/vpngate/`, `apps/gate_gui/lib/core/vpn_gate_presentation.dart`, `apps/gate_gui/lib/widgets/vpn_gate_filters.dart` | `docs/VPN_GATE.md`, `docs/VPN_GATE_VALIDATION.md`, and the VPN Gate tests listed by `.github/workflows/gate-build.yml:161-183` |
| User-visible errors and 21 locales | `apps/gate_gui/lib/core/user_facing_errors.dart`; `apps/gate_gui/lib/core/l10n/` | `apps/gate_gui/README.md:33-76`; keep catalogue coverage tests in scope |
| CI, packaging and release | `.github/workflows/`, `tool/`, `packaging/` | `CONTRIBUTING.md`, `docs/RELEASE.md`, then matching `docs/HANDOVER.md` release section |

These paths are entry points, not a substitute for following the call chain or
the specific behavioral contract. `docs/IMPLEMENTATION.md` currently carries
older v0.4.0 progress framing; use its platform diagram as architecture context,
not as current version or test evidence. `docs/RELEASE.md` itself identifies
its candidate metadata as separate from proof of publication.

### Test and review baseline

The pinned Flutter toolchain is 3.44.7, commit
`84fc5cbb223bc12f83d65b647ff8a56caf779ffd` (`CONTRIBUTING.md:64-76`,
`.github/workflows/ci.yml:22-23`). Resolve the SDK only from
`apps/gate_gui/android/local.properties`; do not infer a correct SDK from PATH.
For a GUI change, run the `CONTRIBUTING.md:208-218` sequence from
`apps/gate_gui`: `flutter pub get --enforce-lockfile`,
`dart format --output=none --set-exit-if-changed lib test`,
`flutter analyze --no-pub`, then `flutter test --no-pub`. Linux CI excludes
platform-specific goldens from its widget pass and runs Linux goldens separately
(`.github/workflows/linux.yml:93-94`); use the pinned host appropriate to each
golden suite. For Rust, follow the exact relevant commands and locked toolchain
from `CONTRIBUTING.md` and `.github/workflows/ci.yml`.

At takeover, neither `flutter` nor `dart` resolved on PATH and
`apps/gate_gui/android/local.properties` was absent. No Flutter command ran in
that environment; the outstanding 25-file patch has not been independently
validated in this takeover. Resume with the pinned SDK already present or with
candidate-bound CI output. Record tests as not run until the exact command has
fresh output. Do not install or mutate a toolchain just to manufacture a local
green result.

2026-12-23 maintainer follow-up: the 25-file takeover patch was reviewed and kept.
The full QA matrix and evidence report now live in `docs/qa/` (see
`docs/README.md`). During review, one additional update/exit race was fixed:
`downloadUpdate()` refuses to start while `_exitCleanup != null`, and
`_disconnectForExit()` cancels `_updateCancellation` and increments
`_updateOperationGeneration` before draining pending work. `audit_cleanup_test.dart`
gains the Dart regression; `tool/tests/test_gate_update_exit_race.py` guards
the source contract; CI now runs it. The full Python guard suite is 204 tests
(`Ran 204 tests in 6.167s OK`). Flutter/Rust remain NOT RUN locally.

Fresh takeover verification (2026-12-22, current dirty worktree): the existing
bundled Python ran the following source-contract checks without installing
anything; all 11 tests passed in 0.247 s:

```text
python -B -m unittest -v tool.tests.test_failure_code_coverage tool.tests.test_gate_l10n_keys tool.tests.test_gate_diagnostic_copy_path
```

This is static/source-contract evidence only, not Flutter execution or live VPN
acceptance. `git diff --check` also passed after the documentation edit. The
fork's `gate-build.yml:161-183` already includes the two affected Dart test files,
`user_facing_errors_test.dart` and `audit_cleanup_test.dart`; a future CI run must
contain the dirty patch before its green result can validate that patch.

### Exact pre-existing worktree changes

The checkpoint is the `git diff --stat` recorded immediately before this
section was added: 77 insertions and 1 deletion in exactly these 25 files.

- Localization/catalogues (21): `apps/gate_gui/lib/core/l10n/{ar,de,en,es,fa,fr,id,it,ja,ko,nl,pl,pt,ru,th,tr,uk,vi,zh_cn,zh_hk,zh_tw}.dart`.
- `apps/gate_gui/lib/core/user_facing_errors.dart`: maps
  `SYSTEM_PROXY_APPLY_FAILED` to `diag_fix_restore_platform_state`.
- `apps/gate_gui/lib/state/app_controller.dart`: defers update installation
  during exit cleanup/data clearing and uses `operation_failed` when an install
  failure has no `lastError`.
- `apps/gate_gui/test/audit_cleanup_test.dart`: regression for a ready package
  during hanging disconnect cleanup.
- `apps/gate_gui/test/user_facing_errors_test.dart`: all-locale system-proxy
  remediation assertion.

Do not stage, revert, fold into another patch, or claim these changes as the
current takeover's implementation. First establish their owner and run their
focused tests on the pinned toolchain. The diff summary is a checkpoint, not a
replacement for later `git diff` review.

### Scope inherited from the previous project conversation

The referenced archived session is
`session-f70b94be-8224-4eb8-a0c3-273c73a2b601` (title `VPN-Gate项目`). Its
unfinished direction was broad feature/experience QA, expert review and
evidence-backed improvements. Carry that forward as a prioritization goal, not
as proof that every area was tested or a release was authorized. Work in slices:

1. Build a subsystem checklist from the docs index and current code; mark each
   item with its test(s), real-platform dependency, latest candidate evidence,
   and known coverage gap.
2. Rank improvements by reproducible user impact. For each selected change,
   preserve the existing interface contract, add a targeted regression, run the
   owning test suite and relevant neighboring tests, then request an independent
   code review before integration.
3. For networking, VPN lifecycle, privilege, installation, upgrade or data
   deletion, use the isolation and evidence contracts in `CONTRIBUTING.md` and
   `docs/RELIABILITY_TESTING.md`. A deterministic unit test is not real-device
   acceptance.
4. Update the appropriate subsystem guide and append exact-candidate results to
   the existing validation/release record; avoid a duplicate project handbook.

The main project is this standalone Gate application, not the adjacent
`D:\DSH_Desktop_Work\dsh-plugin-vpngate` collector/import plugin. Last recorded
release evidence is the 1.0.90 section below (build `50989189938`, distribution
release `492397888`, backup `/srv/gate-backups/gate-1.0.90-before-50989189938`).
Those are historical records, not a new public availability check in this
takeover. Preserve the release evidence under `_release/gate-1.0.90/` when
available; this takeover has not deployed or republished any package.

The previous chat is not needed to find the project baseline after this section
is preserved. The user plans to remove the old conversation after handover;
no session was deleted in this takeover. Any direct deletion of its DSH session
archive is a separate operation;
keep the archive until DSH has exited, then handle deletion only with the
required explicit confirmation and a supported session-storage operation.

The directory and crate names still say `gate`. That is deliberate: renaming a
Rust crate rewrites every `use` path and every CI cache key for no user-visible
gain. Everything a user can see —window titles, executable names, data folder,
installer, tray menu, notifications —says Gate.

## The surface other tools key on

Anything outside this repository that talks to Gate needs these names, and they
changed in 1.0.7/1.0.8. Update such a tool when it starts reporting "engine not
found" instead of assuming the app is broken.

| Surface | Value |
| --- | --- |
| Windows engine pipe | `\\.\pipe\xyz.gate.vpn.engine.v1-ui-<pid>-<counter>` |
| Windows data folder | `%LOCALAPPDATA%\Gate` (`config.json`, `logs\engine.jsonl`, `logs\gui.jsonl`) |
| Windows launcher | `Gate.exe` next to `gate-engine.exe` |
| Window class | `FLUTTER_RUNNER_WIN32_WINDOW`, title `Gate` |
| Android application id | `xyz.gate.vpn`, engine channel `xyz.gate.vpn/engine` |

The pre-rename `%LOCALAPPDATA%\Gate` tree is never read. That is intentional —Gate starts with a clean profile by design.

## Building

```powershell
gh workflow run gate-build.yml -R skykov/gate --ref main -f version=1.0.9 -f only=all
gh run list -R skykov/gate --limit 3
gh run download <run-id> -R skykov/gate -D D:\DSH_Desktop_Work\_artifacts\gate-final-<run-id>
```

`only` accepts `all`, `windows`, `android`, `verify`. The Windows job also runs
the update-helper regression tests, so a green run means the whole portable
install path compiles and passes on a real MSVC toolchain.

## Release artefacts

| What | Where |
| --- | --- |
| Downloaded CI artefacts | `D:\DSH_Desktop_Work\_artifacts\gate-final-<run-id>` |
| Curated release folder | `D:\DSH_Desktop_Work\_release\gate-<version>` |
| Distribution mirror (GitHub Releases) | `https://github.com/skykov/gate-dist` |
| Origin server | `ubuntu@168.107.49.56`, static root `/srv/gate-dist` |
| Public base URL | `https://dl.903333.xyz` (Cloudflare in front, `no-store`) |
| Installer script source | `packaging/windows/gate.iss` (Inno Setup 6) |

The release folder holds the three packages plus the evidence that they are the
ones CI produced: `latest.json`, `notes-<version>.html`,
`package-verification.json` (signatures, CRCs, PE headers, content digests),
`public-verification.txt` (sizes and hashes measured over the public URL) and
`server-publication.json` (what the origin recorded when it swapped the files).

## Publishing steps

```powershell
$py = 'C:\Users\wangx\AppData\Roaming\dsh-desktop\harness\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
& $py tool/gate_verify_release.py --release D:\DSH_Desktop_Work\_release\gate-<version>
& $py tool/gate_release_notes.py --artifacts <artefact-dir> --version <version> --out <release-dir>\notes-<version>.html
& $py tool/gate_deploy_stage.py --release <release-dir> --stage /tmp/gate-final-<run-id> --run <run-id>
```

1. `gate_verify_release.py` refuses to continue unless every package matches the
   manifest it was published with.
2. `gate_release_notes.py` writes the Chinese release page from the real file
   sizes and hashes.
3. `gate_deploy_stage.py` emits a bash script with hard size/hash assertions, an
   atomic swap through temporary names, a rollback path and a backup under
   `/srv/gate-backups/`. Copy the three packages to the server first (the origin
   pulls them from the mirror at LAN speed), then run the script with `sudo -n`.
   The script writes `publication.json` into the **stage directory**, not the
   served root, so pull it back before `/tmp` is cleared:
   `scp ubuntu@HOST:/tmp/gate-final-<run>/publication.json <release-dir>/server-publication.json`.
4. Re-check the public URLs with `tool/gate_verify_release.py --url` or the
   project's public-verification script; a green origin is not proof that
   Cloudflare is serving the new bytes.

## Keys and hosts

| What | Where |
| --- | --- |
| SSH key for the origin | `D:\DSH_Desktop_Work\_tmp\gate_id` (copy of `gate_vps.key`, ACL-restricted) |
| Android signing | CI secret `GATE_KEYSTORE_BASE64` + `GATE_KEYSTORE_PASSWORD`; without them CI generates a throwaway key, so the APK cannot upgrade an installed copy |
| GitHub CLI | always pass `-R skykov/gate` (the checkout's `origin` still points at the upstream project) |

## What changed in 1.0.8

Gate owns `%LOCALAPPDATA%\Gate` outright. A pre-1.0.7 folder is ignored rather
than migrated, so the first launch after this build starts with empty profiles —the intended behaviour for a new application. The update cache, the engine log
and the GUI log all live under that one folder.

## What changed in 1.0.9 —1.0.12

- 1.0.9 —the account-import subtitle no longer says "generated by Gate"; it
  names the official WARP client, because that is what actually generates the
  file.
- 1.0.10 —`APP_DATA_UNAVAILABLE` has its own title and advice in all 21
  catalogs. Before this, a blocked write to `%LOCALAPPDATA%\Gate` rendered as
  "operation failed, retry", which can never succeed.
- 1.0.11 —`ENGINE_BINARY_MISSING`, `ENGINE_START_FAILED` and
  `ENGINE_START_TIMEOUT` are named and point at the program files (antivirus
  quarantine, half-extracted archive) instead of the generic retry text.
- 1.0.12 —the install path is named the same way: `UPDATE_STORAGE_UNAVAILABLE`
  (data folder), `UPDATE_PACKAGE_INVALID` (download again),
  `UPDATE_HELPER_UNAVAILABLE` (program files),
  `UPDATE_PLATFORM_UNSUPPORTED` and `UPDATE_INSTALL_LAUNCH_FAILED` (install the
  release by hand). `UpdateDownloader.acceptsAsset` exposes the URL policy so
  the mirrored release layout is asserted without a network call.
- `_release/gate-1.0.10/failure-code-coverage.md` records the audit: 72 codes
  thrown, 58 named, 49 documented as still generic, with the rule that an
  unknown code is never appended to a user message.

The two "cannot start" families are the ones users report as "won't open".
Anything that renders `operation_failed` still hides its cause on purpose —adding a `diag_fail_<CODE>` entry is the sanctioned way to name a new one.

## What changed in 1.0.13 - 1.0.17

- 1.0.13 —every client-raised code with a repair path is named: the five
  `CHAIN_FILE_*` codes, and a guard (`test_failure_code_coverage`) fails the
  build when a thrown code has no `diag_fail_` entry.
- 1.0.14 —the last three engine codes without a title
  (`ENDPOINT_PIN_REFRESH_FAILED`, `ENDPOINT_PIN_RETRY_FAILED`,
  `LINUX_PLATFORM_FAILED`) are named, so all 69 contract codes have one. The
  release page also links each package instead of only printing its name.
- 1.0.15 —the updater replaces the launcher in one step (`MoveFileExW` with
  `MOVEFILE_REPLACE_EXISTING` through a `.new` staging name), so an interrupted
  copy can no longer leave a zero-byte `Gate.exe`; a cancelled elevation keeps
  the verified package instead of deleting it; an archive that wraps the
  launcher in a folder is refused.
- 1.0.16 —a snapshot failure keeps its own code in the banner: 26 codes the
  engine already annotated with a remediation token now render the engine's own
  advice instead of the generic retry. The diagnostics page opens the way the
  settings row does, and a network-quality row no longer disappears when the
  capability is merely unknown.
- 1.0.17 —the diagnostics page ends with a judgement: 67 rules rank the
  likeliest causes, each naming the checks that justify it and the repair the
  engine already suggests (`assets/diagnostics/rules.json`, compiled once by
  `DiagnosticRuleSet`, evaluated in under a millisecond). `test_diagnostic_rules.py`
  checks the table statically; `diagnostic_reasoner_test.dart` checks it at
  runtime, including the evaluation budget.

`diagnosticFailureTitle` now accepts a code the GUI raised itself, so
`APP_DATA_UNAVAILABLE` is titled on the diagnostics page as it already was in
the banner. Known gap: the engine sometimes reports a connection failure
through the snapshot with a message and no code; the banner then falls back to
the generic text. Giving those errors a code is the next fix.

- 1.0.18 —the generic banner stops hiding the reason. `connection_error_wire_code`
  fell back to the Rust `Debug` spelling, so `PlatformSetupFailed` reached the
  client as `PLATFORMSETUPFAILED` while every catalogue key was
  `PLATFORM_SETUP_FAILED`; the lookup never matched and every unnamed failure
  collapsed into "the operation could not be completed". The engine now derives
  underscored codes from the variant name (`snake_case_code`), and
  `lib/core/engine_code_aliases.dart` maps the spellings already in the field
  (`PLATFORMSETUPFAILED`, `PIN_MISMATCH`, `TRANSPORT_UNAVAILABLE`, — onto their
  catalogue names. `PLATFORM_SETUP_FAILED`, `PLATFORM_PERMISSION_DENIED` and
  `ENDPOINT_UNREACHABLE` gained titles and repairs in all twenty-one catalogues,
  so the adapter failure now says the adapter is the problem instead of asking
  for a retry that cannot work.

  The GUI also records every distinct connection failure —  `AppController._logConnectionSnapshot` writes `code`, `retryable`,
  `failure.code`, the sanitised detail and the warning into `gui.jsonl` once per
  failure (and again after a reconnect) —because the engine reports this class
  of failure through the snapshot stream without writing its own log line.

  Uninstall stops leaving a configured-looking app behind: `gate.iss` asks
  whether to delete the accounts, settings and logs, and `onboardingComplete`
  only counts while `%LOCALAPPDATA%\Gate\config.json` still exists. The Windows
  runner manifest keeps `asInvoker`: requesting administrator in the manifest
  makes `mt.exe` fail (`LNK1327`) during the Flutter Windows link, and the
  evidence so far points at a configuration the engine refuses rather than at a
  missing token. Elevation waits until `gui.jsonl` names the failing code.

Known gap after 1.0.18: the engine's own log stays silent for connection
failures that never reach a transport, so the GUI log is the only evidence for
them; the next step is to log the rejection reason where `connect` refuses.

## What changed in 1.0.19 - 1.0.20

1.0.19 was published and then withdrawn from the mirror; 1.0.20 is the build
that actually fixes the reported symptom.

The reported symptom was "the connection never comes up, and it has been like
this for several versions". The GUI log showed a banner with no code, and the
engine log showed nothing at all, because the rejection happened before any
transport was created.

Root cause, in two layers:

- The engine ran the Windows recovery preflight for any profile that wanted the
  system proxy (`profile.frontends.tunnel || (profile.frontends.http &&
  profile.proxy.system_proxy)`). That preflight reads the recovery journal
  through the Gate Agent service, and no signed build ships that service, so
  `system_proxy = true` failed with "the Gate Agent service is not installed"
  before the tunnel was even attempted. A proxy profile does not need the
  service: it reaches the same end state through the current user's Internet
  Settings. 1.0.20 asks for the journal only when `frontends.tunnel` is set.
- The user-level system proxy itself did not exist. `WindowsSystemProxyGuard`
  only ever talked to the Agent. `crates/gate-engine/src/system_proxy_user.rs`
  now writes `ProxyEnable` / `ProxyServer` / `ProxyOverride`, drops
  `AutoConfigURL`, notifies WinINET, and restores the captured values on drop,
  so a proxy profile connects with no service and no elevation.

Side effects that made the symptom hard to read, fixed in the same range:

- `connection_error_wire_code` derived unlisted codes with
  `format!("{code:?}").to_ascii_uppercase()`, so `PlatformSetupFailed` became
  `PLATFORMSETUPFAILED`, which no catalogue names. The fallback now snake-cases
  the Debug spelling, and Dart accepts both spellings through
  `core/engine_code_aliases.dart`.
- `userFacingFailure` silently dropped the code; the banner now names platform
  setup failures, permission denials and unreachable endpoints, and
  `gui.jsonl` records `scope = connectionError` with `code`, `retryable`,
  `failure` and the engine's own words.
- Disconnecting restores the Windows proxy settings (verified: `ProxyEnable`
  goes back to 0 and the previous server string returns).

Verified on 1.0.20 with `system_proxy = true`, `tunnel = false`,
`auto_connect = true`: the app reaches "已连接/ h2 / ipv6", the registry shows
`ProxyEnable = 1, ProxyServer = 127.0.0.1:8080` while connected, `curl` through
`http://127.0.0.1:8080` returns 200, and clicking disconnect puts the registry
back to `ProxyEnable = 0, ProxyServer = 127.0.0.1:7890`.

Known gaps after 1.0.20:

- A crash while connected leaves the Windows proxy pointing at a dead local
  port. The next start captures that value as if it were the user's own, so the
  machine stays offline until the settings are cleared by hand.
- The engine still logs nothing for rejections that happen before a transport
  exists; the GUI log remains the only evidence for them.
- The Windows runner manifest keeps `asInvoker`. Elevation is not needed for the
  proxy path, and requesting administrator in the manifest still breaks the
  Flutter Windows link (`LNK1327` from `mt.exe`).

## What changed in 1.0.21

Two gaps that the 1.0.20 work exposed:

- A run that dies while it owns the system proxy leaves `ProxyEnable = 1` and
  `ProxyServer = 127.0.0.1:8080` behind, and nothing is listening there any
  more, so the machine stays offline. The next start used to read those values
  as "the user's own settings" and hand them back on shutdown. `claim()` in
  `crates/gate-engine/src/system_proxy_user.rs` now recognises a snapshot that
  points at the very listener this connection is about to advertise as its own
  leftover, logs it, and turns it off instead. Verified on a build with a
  simulated leftover: `ProxyEnable` goes from 1 to 0 across a connect/disconnect
  cycle.
- Two rejection paths never logged anything, which is why the reported failure
  had no engine-side evidence at all: the Agent recovery preflight and the
  platform VPN start both returned an error without a word. Both now write a
  warning naming what refused and why.

Known gaps after 1.0.21:

- If the process is killed while connected, the machine stays offline until Gate
  is started again; the repair happens on the next start, not at kill time.
- The GUI still has no idea that it repaired a stale proxy, so the user only
  sees "connected" rather than "your previous run had left the proxy on".

## What changed in 1.0.22

- The setup program now takes the pre-rename install out of the way. A machine
  that used the old product name had two uninstall entries, an old copy in
  `%LOCALAPPDATA%` that still launched, an old Start Menu folder, an old run
  key, and an old per-user data directory; installing Gate left all of it in
  place. `packaging/windows/gate.iss` sweeps them in `InitializeSetup`
  (`SweepLegacyInstall`) and again before copying files. Nothing is deleted
  unless the entry really belongs to the old vendor id, so a machine that never
  had the old build sees no change.
- The build workflow no longer carries a literal version default. `windows`,
  `android` and `manifest` each resolve the version from `Cargo.toml` unless the
  dispatch input says otherwise, so a build without `-f version=…` is stamped
  with the authored version instead of a stale string. `tool/tests/test_gate_workflow_version.py`
  keeps the `sed` in the workflow and the expectation in the test in step.
- Engine logs are bounded by segment count as well as by size, and a failed
  update check is recorded instead of vanishing.

Known gaps after 1.0.22:

- The legacy sweep runs while the old copy is not running; if the old build is
  still executing, its files are skipped and the entry is removed on the next
  setup run.
- The uninstall prompt that offers to delete accounts, settings and logs cannot
  be exercised by the automated guards; it is verified by inspection only.

## What changed in 1.0.23 - 1.0.25

The node list stopped belonging to somebody else.

- The pool now has an origin we run: `https://dl.903333.xyz/vpngate/pool/latest.json`
  is a manifest (`data_commit`, `server_count`, per-file `bytes`/`sha256`), and the
  pinned files live at `https://dl.903333.xyz/vpngate/<commit>/pool/servers.json`
  and `.../countries.json`. `crates/gate-core/src/vpngate/download.rs` builds no
  other shape, and `pool.rs` verifies every byte and digest against the manifest
  before it replaces the cached copy. A list that does not verify is discarded.
- The manifest is produced on the origin (`dl.903333.xyz/vpngate/pool/`): a
  Cloudflare Worker dispatches the job every hour at :29 and :59 UTC, it runs
  `python -m mirror sync`, fetches `https://www.vpngate.net/api/iphone/`, merges
  the probe results kept in Worker KV, and publishes a new commit. The workflow
  never probes a node itself. `skykov/gate-pool` is only a fallback copy of those
  bytes, refreshed by its own `.github/workflows/sync.yml` at :07 each hour; it
  fetches nothing from VPN Gate and rewrites nothing.
  Clients never contact a third-party raw/ jsdelivr path that belongs to another
  account any more; the two old URLs are still accepted only to keep an existing
  cache usable until it expires (`download.rs::legacy_cache_url`).
- The release feed and the update agent string moved to the repository we own
  (`skykov/gate-dist`), so an installed copy asks our host and our release page
  rather than a mirror run by someone else.
- The Android job survives a throttled artefact repository: `settings.gradle.kts`
  and `build.gradle.kts` ask the Google-run Maven Central mirror before
  `mavenCentral()`, and the APK step gives Gradle a retry budget. Two releases
  were lost to a single `429` before this.
- The setup program now clears every legacy uninstall record (both the 32-bit and
  the 64-bit hive) and every legacy data folder, not just the first one it found.

Known gaps after 1.0.25:

- `cdn.jsdelivr.net/gh/skykov/gate-pool@<commit>/...` answers 404: jsdelivr
  resolves branches, not arbitrary commits, for this repository. The pinned
  fallback therefore has no host behind it and the origin is the only pinned
  source; `@main` and `@latest` still answer, the latter up to an hour stale.
- Nothing in the app shows which origin the node list came from, so a `source_url`
  change is only visible in the engine log.

## 1.0.26

- The whole node-list chain is ours: origin, mirror repository, client URLs. The
  bullet above records the split between the origin job and the fallback copy.
- The reference port and the vendored patches carry our name: `go.mod` points at
  `skykov/gate`, the patch notes file became `GATE-PATCH.md`, and the working
  tree directory and this checkout now sit in `gate-src`.
  `tool/tests/test_no_legacy_brand.py` no longer skips `oracle/` or
  `third_party/`, because we patch those trees too.
- Our own tooling and docs point at `skykov` instead of the retired account. The
  legacy strings that remain are the cleanup lists an installer and the purge
  path need in order to remove an old install.
- A connection failure now takes over the notice slot instead of stacking a
  second banner on top of it (`AppController.visibleNotice`).
- `git push` over the SSH SOCKS tunnel is not usable for authenticated pushes on
  this host: `ServicePointManager` rejects the `socks5h` scheme and the push
  stalls. Use the local HTTP proxy on 7890 with an `x-access-token` basic header.
  `ls-remote` still works over SOCKS, which makes a hang look like a credential
  problem rather than a transport one.
- The mirror README now states which stage produces the list and which stage only
  copies it, so the two schedules are not confused for each other.

## 1.0.27

- The pinned read has a second host again, and the earlier "known gap" is closed.
  The digest in the manifest is the origin's own snapshot id, not a git commit, so
  a raw-host path could never serve it. The mirror now tags every state it copies
  as `pool-<data_commit>` and jsdelivr resolves that tag: verified against
  `cdn.jsdelivr.net` and `fastly.jsdelivr.net` at 200 with the digest intact.
  The prefix is not cosmetic — GitHub rejects a ref whose name is exactly a
  40-character hash, which is what the first attempt ran into
  (`pre-receive hook declined`).
- `crates/gate-core/src/vpngate/transfer.rs` therefore builds
  `https://{host}/gh/{MIRROR_REPO}@pool-{sha}/{path}` for a pinned file, and the
  raw-host candidate is gone: on every network that could not reach the origin it
  would have been an extra request that could only fail. `download.rs::pinned_path`
  strips `TAG_PREFIX` before it validates the digest, so a cached manifest keeps
  recognising its own files.
- The scheduled test column now reports a test that ran. `pool_sync.py` probes
  every node it publishes: it sends the first packet an OpenVPN client sends, over
  the transport and port the node's own configuration names, and requires that
  node's `P_CONTROL_HARD_RESET_SERVER_V2` answer. Over TCP the packet needs its
  two-byte length prefix, without which SoftEther closes the connection and the
  probe looks dead. Current list: 99 nodes in the source, 53 answered, 46 did not;
  the pool keeps 343 nodes from earlier rounds and probes the ones that are still
  listed. `gate-pool.timer` now runs every ten minutes and `PROBE_MAX_AGE` is
  eight, so a published result stays inside the client's fifteen-minute window.
- The GUI no longer turns "never measured" into "expired". `VpnGateServerRow`
  derives `expired` from a real `checkedAt` only, and labels a node with no
  observation as untested (`gate_vpn_untested`, all 21 catalogs). The transport
  badge already came from `probe_reason`; the pool used to write a literal `udp`
  for every node, so the badge was a guess — it now matches the configuration.
- A verification pass needs a user agent: the mirror answers a bot-looking
  `Python-urllib/3.10` with 403 but serves the same bytes to `curl` and to
  `Gate/<version>`. Use `-A` when checking the pool by hand.
- The Android job lost a second APK build to `429 Too Many Requests` while
  resolving the Kotlin Gradle plugin, because plugin resolution ignored
  `settings.gradle.kts`. The mirror now also arrives as a Gradle init script
  (`packaging/android/maven-mirror.init.gradle`, copied into
  `$HOME/.gradle/init.d`), and `actions/cache` holds `~/.gradle/caches` so a warm
  runner never asks the network at all.

- That init script is gone: Gradle prefers settings repositories, so a project-level
  `allprojects { repositories }` fails configuration outright, and the Google mirror
  serves a Kotlin plugin POM whose bytes do not match the digest recorded in
  `apps/gate_gui/android/gradle/verification-metadata.xml` — dependency
  verification then aborts the build. The job keeps only `actions/cache`, which is
  what actually removed the 429s.
- 1.0.27 is published. Build 49635917714 (all four jobs green), mirror release
  `v1.0.27`, `public-verification.txt` beside the assembled packages. The published
  `latest.json` carries no `extras` field; `crates/gate-core/src/update.rs` never
  reads one, so the setup executable is published next to the packages without
  changing what a client installs.
- 1.0.28 is published. Build 49649553461 (all four jobs green), mirror release
  `v1.0.28`, `public-verification.txt` beside the assembled packages. A node the
  upstream list no longer names is now labelled as removed instead of ageing into
  "expired", and the guard modules are checked against the pipeline so a test file
  that nobody runs cannot hide in `tool/tests` again.
- 1.0.29 is the mirror fix. A pinned pool read asks the tag
  `pool-<data_commit>` first and the branch form second, because the mirror may
  hold no tag at all: GitHub's scheduler never fires in these repositories. A
  probe workflow with `cron: */5` was committed to `skykov/gate-pool`, crossed two
  trigger points, and produced no run (zero `event=schedule` runs across both
  repositories, ever). The mirror's cadence is therefore a maintainer dispatch, not
  a timer, and the branch read is only honoured when its bytes match the digest the
  manifest names.

## 1.0.29

The pinned mirror fallback had one hole: a mirror only answers a pinned commit
when it carries a `pool-<commit>` tag, and the GitHub scheduler never fires in
these repositories, so a mirror can sit on its branch with no tag at all.
`resource()` now tries the tagged shape first and only after every tagged host
has failed does it race the unpacked branch path, which still has to match the
`sha256` in the index — a mirror one snapshot behind is rejected at verification
instead of being served as current.

The pool's "remote VPN check" column is now produced by our own probe
(`tool/gate_pool/vpn_probe.py`): OpenVPN inside the `gateprobe` network
namespace, then a certificate-validated HTTPS request through it. Only that
combination counts as verified; failures record the stage (`openvpn` or `https`)
and are retried once. Results are attached to a node only when its id, its
configuration digest and its transport all still match.

Two things worth remembering about that host:

* the Oracle image ends its `FORWARD` chain with a `REJECT`, so the namespace
  needs `iptables -I FORWARD 1`; an appended rule never matches;
* `openvpn` without a network namespace would take over the default route and
  cut the machine off, which is why the probe never runs that way.

The probe sizes its own batch: it takes 24 nodes while the pool is mostly
unmeasured, 12 while a tail remains, and settles at four. It also retries a
non-verified node once, because VPN Gate nodes are busy relays rather than
stable hosts — a single lost handshake is not a verdict.

## 1.0.29 delivery evidence (2026-12-16)

**Build** run `49658645017` on head `3a3ddb3`, four jobs green: Regression
checks, Windows x64, Android arm64-v8a, Collect artefacts. A second run
`49672592472` on head `8d1d1a7` proved the new CI guard steps without changing
the artefacts.

**Artefacts** (sha256 as published):

```
Gate-1.0.29-windows-x64.zip        29,863,677  5673b233db987a3689d5f2674621ae4b9bcc2b9c5a71ad5b29fb2964bffd2ebb
gate-1.0.29-android-arm64-v8a.apk  20,856,928  095ea6a40d0ec9098f15ca2126ce4654f48a30804ef22b453d648f202683ec16
Gate-Setup-1.0.29-x64.exe          21,275,090  a9ee97a835b7c2d5e6ce8b8e3a7b7c6226458b9bb2ffc25557e8995c1e1ea107
notes-1.0.29.html                       4,168  89467700e8d7a0b00bb7cd2d33cb9dae837b98a4e158833fe96d88f9a3578872
```

**Published** as `skykov/gate-dist` release `483983123` (tag `v1.0.29`) and deployed
to the origin; `gate-dist.service`, `gate-pool.timer`, `gate-pool-probe.timer` and
`gate-geo-refresh.timer` all reported `active` after the deploy.

**Public checks from the origin host** (`tool/release/verify_release.sh`):

```
/latest.json                       200  792 B  version 1.0.29, 2 artifacts, no-store, DYNAMIC
/files/Gate-1.0.29-windows-x64.zip 200  29,863,677 B  sha_match=yes, immutable, HIT
/files/gate-1.0.29-…-v8a.apk       200  20,856,928 B  sha_match=yes
/notes/1.0.29                     301  -> /notes/1.0.29/  200  4,168 B
/vpngate/pool/latest.json          200  542 B  server_count 419, commit e7adf794012b
/geo/cn.dat                        200  238,553 B
```

**Pinned pool read** for the same commit: `/vpngate/e7adf794012b/pool/servers.json`
and one node configuration under `/vpngate/e7adf794012b/pool/configs/<sha>.json`
both returned `200` with byte lengths matching the manifest, and the configuration
now carries `public, max-age=31536000, immutable` (it used to fall through to
`no-store`). The mirror forms were checked too: `@pool-<commit>` on jsDelivr and
the plain branch form both matched the manifest digest for the commit that was
current at the time.

**Remote-check column**: 419 nodes in the pool, 96 listed upstream; 39 `verified`
(https_ms median 499, fastest 183), 51 `failed`, and only the nodes that had just
appeared in the upstream list were still unmeasured. Both the guest-side probe and
the pool generator agree with `validate_pool.py`, which prints `VALID` after every
refresh.

**Still open**: driving the installed client by hand. The portable 1.0.29 package
does start (`Gate.exe` 1.0.29+29 with a `gate-engine` child), but this session can
no longer capture its window — `PrintWindow` returns a blank frame (Flutter does
not answer it) and `CopyFromScreen` returns the window behind it or white. Gui
verification therefore waits for the user to be at the machine; nothing else in
this list depends on it.

### The Setup installer ships no Gate Agent service

Found on 2026-12-16: an install that came from `Gate-Setup-*-x64.exe` cannot
connect, because `packaging/windows/gate.iss` never registers the `GateAgent`
service that `crates/gate-engine/src/windows_agent.rs` requires — the MSI
(`packaging/windows/Gate.wxs`) does. The machine's own log carries
`warning=the Windows platform VPN failed: Windows Agent service startup failed:
the Gate Agent service is not installed` at `2026-12-15T17:20:59Z`.

Details, the one-command remedy for existing installs, and the planned
`[Run]`/`[UninstallRun]` change live in `docs/WINDOWS-AGENT-SERVICE.md`. The fix is
intentionally not applied yet: no Inno compiler on the build host, so the script
cannot be compiled before it ships.

## 1.0.30 — the Setup installer now registers the agent service

Round three of the unattended night. The Setup installer shipped a real defect:
`packaging/windows/gate.iss` never created the demand-start `GateAgent` service,
and `crates/gate-engine/src/windows_agent.rs` refuses to talk to the agent
without it (`the Gate Agent service is not installed`), so every Setup install
could never connect. The MSI path was fine, which is why this survived until now.

`gate.iss` now mirrors the MSI exactly — same name, same `--service` argument,
same display name, same description, same SDDL
(`D:(A;;CCDCLCSWRPWPDTLOCRSDRCWDWO;;;SY)(A;;CCDCLCSWRPWPDTLOCRSDRCWDWO;;;BA)(A;;CCLCDSWR;;;IU)`),
and `[UninstallRun]` stops then deletes the registration so it cannot outlive the
binaries. `tool/tests/test_gate_installer_service.py` fails the build if the two
installers ever disagree again, and the Windows job compiles `gate.iss` with
`ISCC` on every run, so a broken script fails here rather than on a customer's
machine.

Still unverified: whether the installed service actually starts the engine and
carries a real connection. That needs an elevated install on a machine someone is
sitting at. The manual remedy for an existing install is in
`docs/WINDOWS-AGENT-SERVICE.md` (`sc create` / `sc description` / `sc start`).

## 1.0.31 — the Setup installer now copies the MSI SDDL verbatim

1.0.30's `gate.iss` carried a hand-expanded SDDL
(`D:(A;;CCDCLCSWRPWPDTLOCRSDRCWDWO;;;SY)…(A;;CCLCDSWR;;;IU)`) whose bits did not
match the MSI's `PermissionEx` mask
(`D:P(A;;0xF01FF;;;SY)(A;;0xF01FF;;;BA)(A;;0x14;;;IU)`); a standard-user connect
would have failed with access denied. 1.0.31 changes `sdset` to the exact MSI
string and tightens `tool/tests/test_gate_installer_service.py` to read the
`Sddl` and `ServiceInstall Description` attributes out of `Gate.wxs` and require
those exact strings in `gate.iss`.

Build run `49712230128` (head `b1882ec`) four jobs green; the Windows job (id
`153135299308`) log shows `Successful compile (15.703 sec). Resulting Setup
program filename is: D:\a\gate\gate\dist\Gate-Setup-1.0.31-x64.exe`.
Release `484245136` (`https://github.com/skykov/gate-dist/releases/tag/v1.0.31`),
deployed to the origin, verified from the host: latest.json 1.0.31, zip/apk sha
match, notes 4,187 B, pool commit `dd6ad8f0…` 289 nodes. Full evidence in
`D:\DSH_Desktop_Work\_release\gate-1.0.31\public-verification.txt`.

Still unverified: installing the Setup elevated and completing a real connection.

## 1.0.32 — cloud builds sign their payload and pin the Agent signer

1.0.30 and 1.0.31 fixed the installer, but the Agent service they registered
still never came up. The reason was in the payload, not the installer:
`crates/gate-agent/src/windows/auth.rs` (`signer.is_none()` on a release build
yields `InvalidPolicy("a pinned signer fingerprint is required")`), while cloud
builds signed nothing at all; `gate-engine` starts the service with a bare
`StartServiceW` and does not spawn the agent itself, so the service exited at
once. `gate-update`'s `verify_signer_if_signed` already skips unsigned helpers,
which is why nothing else complained.

Cloud builds now sign with Gate's own self-signed identity — CN `Gate Cloud
Build`, SHA-256 fingerprint
`CF4D1EDF832FE31EF40C6B8D370255290530D2646015D01BA133B5A95ACE52AF`, valid to
2029-12-16. In `.github/workflows/gate-build.yml` the Windows job imports the
PFX from the `WINDOWS_SIGNING_PFX_BASE64` / `WINDOWS_SIGNING_PFX_PASSWORD`
secrets, refuses to continue unless the certificate fingerprint equals the
`WINDOWS_SIGNER_SHA256` variable, signs every `.exe`/`.dll` in the Release
folder with `signtool` (wintun.dll keeps WireGuard's upstream signature), and
verifies each one with `tool/verify_windows_authenticode.ps1
-AllowPinnedUntrustedRoot`. `packaging/windows/gate.iss` takes the fingerprint
through the `SignerSha256` define and writes `binPath`
`--service --signer-sha256 <fingerprint>`; `ISCC /DSignerSha256=…` is passed in
the same job. `tool/tests/test_gate_installer_service.py` gained
`TheServiceUnderstandsTheSignedEngine`, which fails the build if the define,
the flag, the workflow's three env names, the wintun exclusion or the verify
step ever go missing. Rotation (three years): new cert → upload the two secrets →
set the variable → the next build re-signs; nothing in the source needs editing.

Build run `49719992848` (head `49a2730`) four jobs green. Local signature check
on the downloaded zip: `Gate.exe`, `gate-engine.exe`, `gate-agent.exe`,
`gate-uninstall.exe`, `gate-update.exe`, `flutter_windows.dll` all carry
CN=Gate Cloud Build and the certificate RawData hash equals the pinned
fingerprint; `wintun.dll` is Valid, CN=WireGuard LLC. Release `484291313`
(`https://github.com/skykov/gate-dist/releases/tag/v1.0.32`), deployed and
verified from the origin: latest.json 1.0.32, zip/apk sha match, notes 4,231 B
listing the signer change, `/geo/cn.dat` 200. The 1.0.32 bump also fixed
`apps/gate_gui/pubspec.yaml`, which had been stuck at `+29`.

Still unverified: an elevated Setup install on a clean machine with the service
staying Running and a real connection through the GUI. Also: the origin root
filesystem was at 96% after the pre-deploy backup copy — old release files and
the `gate-1.0.30`/`gate-1.0.31` backups are waiting for the owner's go-ahead.
Full evidence in `D:\DSH_Desktop_Work\_release\gate-1.0.32\public-verification.txt`.

### Field note: a portable payload started inside the harness workspace cannot write outside it

Testing 1.0.32 by unpacking the zip under `D:\DSH_Desktop_Work\_tmp\zip-1032-check`
made the GUI show "cannot read or write the saved configuration" on the chain
proxy page and "Proton setup failed", while the engine logged nothing. A minimal
Rust writer compiled for the mingw target and placed in the workspace gets
`PermissionDenied` (5) creating directories under `C:\Users\...` or under `D:\`
outside the workspace tree, while the same binary copied to `C:\ProgramData` or
`D:\` (outside the workspace) succeeds. The harness sandbox appears to restrict
writes by the executable's location, not by the token. Copy the payload out of
the workspace (`C:\ProgramData\gate-test-1032`) before launching it; with its
config under `%LOCALAPPDATA%` the engine then writes `logs/engine.jsonl` and the
`initial-identity` lock normally. Two Gate instances cannot run side by side:
`Local\xyz.gate.vpn.ui.<sid>` in `apps/gate_gui/windows/runner/main.cpp` forwards
a second launch to the running window and exits 0.

The engine side was then proven without the GUI at all: launching
`C:\ProgramData\gate-test-1032\gate-engine.exe --config <copy>\config.json --pipe
\\.\pipe\xyz.gate.vpn.engine.v1-<label>` and speaking the framed protobuf protocol
(4-byte big-endian length + `ControlRequest`, see `proto/gate/v1/control.proto`)
to that pipe returns, against a copy of the real profile store: `chain_profile`
`list` → `error: null` with the two saved profiles (`WARP via WireGuard`,
`Proton guest`); `import` → new `socks5_proxy` profile; `remove` → back to two;
`proton_vpn` `{"action":"get"}` → the guest profile; `list_vpn_gate` (field 43) →
254 nodes with `pool.vpn_status` verified 137 / failed 89 / unknown 28. So the
store reads, encrypts, locks and deletes normally once the engine runs outside
the workspace; the two red toasts seen in 1.0.32 were the harness sandbox, not a
regression. A repeatable client for this lives in
`D:\DSH_Desktop_Work\_tmp\pipeprobe.py` (hand-rolled protobuf, no dependencies).
### Pool probe: sweep every listed node, one namespace per worker (2026-12-16)

The client treats a remote check older than fifteen minutes as expired, while
`tool/gate_pool/vpn_probe.py` used to take only 24/16/8 nodes per ten-minute
slot once the pool was measured — a 99-node list took about two hours to go
round. Now a pass sweeps up to `MAX_SWEEP=200` listed nodes, least recently
probed first, in parallel across `gateprobe` plus `gateprobe1..3` (one veth and
subnet each from `setup_probe_ns.sh <ns>`), persisting `vpn-probes.json` after
every node inside a lock so a hung node cannot cost the pass's progress.
Measured 2026-12-16 07:58–08:02Z: 99 nodes in ~3.3 minutes, 73 verified /
26 failed; after `gate-pool.service` the public pool showed 73 fresh verified
out of 161 verified overall.

Pitfall recorded in `docs/POOL-OPERATIONS.md`: never `pkill -x openvpn` to clean
up probe children — all network namespaces share one PID namespace, so the
first parallel sweep killed 52 in-flight tunnels of other workers and turned
verified nodes into failed. Terminate only the `Popen` child you own.

### Field note: the jsDelivr mirror is dispatched by the origin host (2026-12-16)

GitHub's scheduled workflows do not fire in `skykov/gate-pool`, so the mirror
went stale after the last manual dispatch (2026-12-15T22:05:46Z): the origin
published new commits whose `pool-<data_commit>` tags did not exist, and the
jsDelivr branch URL served day-old bytes that still reason the client's digest
validation (`VPN Gate directory has an invalid schema or checksum`).

Fix: the origin host now dispatches the mirror itself. `mirror_dispatch.py`
(root, `/etc/gate-pool-mirror.token` 0600) reads
`/srv/gate-dist/vpngate/pool/latest.json`, checks the mirror's
`git/ref/tags/pool-<commit>`, and only on 404 POSTs a `sync.yml` dispatch;
`gate-pool-mirror.timer` runs at `*:2/10`, a minute after `gate-pool.service`
(`*:0/10`). Files live in `tool/gate_pool/` with guards in
`tool/tests/test_gate_pool_tooling.py`.

Verified 2026-12-16 08:31Z: dispatch run 49754109256 tagged the mirror at
`pool-17f4afd2…`; the five jsDelivr hosts' tag URLs returned the manifest's
digests (countries 1189 B 5a1c7d72…, servers 279817 B fd063859…), and the engine
pipe probe from a host where the raw origin times out finished
`stage=complete` via `primary_cdn`: 264 nodes, verified 158 / unknown 5 /
failed 101, 68 fresh verified within 15 minutes.

Automatic proof 2026-12-16 08:42Z: after `gate-pool.service` published commit
`d55b6bdc48d9bed6d076f51471f4e8b382d538cf`, `gate-pool-mirror.timer` fired at
08:42:15Z, `mirror_dispatch.py` logged `dispatched sync.yml for pool-d55b6bdc…`, and
workflow run 49755955851 finished `success` with the matching tag pushed to
`skykov/gate-pool`.

### Polish audit: what already covers the three open review items

The user review of 1.0.27 listed four items. The double-toast was fixed in
`594c874`. The other three already have machinery in the tree; this note pins
the exact code and tests so later rounds do not rebuild them by guesswork.

1. Connect stage timeout and automatic h3 -> h2 fallback
   - Budget: `crates/gate-core/src/endpoints.rs:214 endpoint_connection_budget`,
     `crates/gate-engine/src/lib.rs:2934-2935 connection_deadline =
     connection_started + endpoint_connection_budget(&profile)`, passed as
     `deadline` into all four runtimes (`lib.rs:2955/3008/3061/3135`).
   - Fallback: `crates/gate-transport/src/endpoint_race.rs` races the candidate
     families (`FAMILY_DELAY` 250 ms, `race_batch` 2 s); guard test
     `native_h3_blackhole_race_times_out_and_preserves_h2_fallback` (`:556`).
   - Presentation now tells the two families apart: `ConnectionPresentation.of`
     (`apps/gate_gui/lib/core/connection_presentation.dart:82-97`) maps
     `connectingH3` to `connecting_h3` and `connectingH2` to `connecting_h2`.
     Both keys were added to the main catalog of all 21 locales
     (`lib/core/l10n/*.dart`; e.g. zh_CN `正在通过 HTTP/3 连接…` /
     `正在通过 HTTP/2 连接…`, en `Connecting over HTTP/3…` /
     `Connecting over HTTP/2…`), so the `localization_coverage_test.dart`
     "all keys in every locale" check still holds. The file is now part of the
     `flutter analyze` list in the `verify` job.

2. Takeover failure rollback
   - Windows tunnel path: `crates/gate-engine/src/windows_agent.rs:2823
     async fn rollback_startup`, recovery preflight at `:3692/3810-3840`,
     `request_recovery()` at `:2038`; the leftover-proxy crash repair landed in
     `9078571 fix(gate): recover from a proxy our own crash left behind`.
   - Current-user proxy takeover (no Agent service installed) lives in
     `crates/gate-engine/src/system_proxy_user.rs` with its pre-takeover
     snapshot restored on disconnect and on the next start.
   - All Agent-path startup failures funnel through `fail_startup`
     (`windows_agent.rs:2922`) -> `abort_startup` (`:2953`) -> `rollback_startup`
     (`:2823`), 13 call sites; `AgentSystemProxyGuard::shutdown_with_timeout`
     (`:1456`) sets `cleanup_confirmed` only after a Restore reply/readback.
   - Fixed 2026-12-16: `UserSystemProxyGuard::shutdown` (`system_proxy_user.rs:120`)
     set `restored = true` before checking `key.write(&self.previous)`, so a
     failed restore silently turned the Drop retry into a no-op. The flag is
     now set only after a successful write, and `Drop` logs a warning when the
     restore fails instead of discarding the error.
   - Also fixed 2026-12-16: the failed-`activate_final` branch of the proxy
     connect (`crates/gate-engine/src/lib.rs:3254-3290`) shut the loopback
     runtime down before restoring the system proxy and discarded a restore
     error. It now restores the guard first, while the listener still serves,
     and logs a warning when the restore fails.

3. Quality-trace sampling and drawing
   - Source: `crates/gate-transport/src/network_quality.rs:18 SAMPLE_INTERVAL =
     1s`, `:19 DELIVERY_HISTORY_SAMPLES = 16`, sampler published once per tick
     by `spawn_sampler` (`:1595-1618`); every sample carries `sequence`,
     `sampled_at_unix_ms` and `monotonic_millis` relative to the first sample.
   - Display: `apps/gate_gui/lib/state/network_quality_controller.dart` slots by
     `(monotonicMillis / 1000).round()` (`:284`), keeps 300 readings, draws a
     60-slot window (`traceFor`, `:431-457`) and derives rates from counter
     deltas (`_intervalRate`, `:400-406`); `QualityTrace`
     (`lib/widgets/network_quality/quality_layout.dart:112-148`) reads
     `known.length/60`.
   - Guard tests: `apps/gate_gui/test/network_quality_controller_test.dart`
     (6 cases) and `apps/gate_gui/test/network_quality_trace_test.dart`
     (5 cases) now run in the `verify` job of `.github/workflows/gate-build.yml`
     alongside `quality_presentation_test.dart`; `flutter` is not installed on
     this host, so the workflow run is the first place they execute.

Evidence (2026-12-16, all runs on `skykov/gate`):
   - `6ca643c` `verify` run `49784727226` - Regression checks success.
   - `98b3aba` `verify` run `49785884917` - Regression checks success (21-locale
     key parity and the new `connection_presentation.dart` analyze entry).
   - `2fa6381` `windows` run `49787718553` - Windows x64 success (restore-armed
     fix compiles).
   - `f48c6f6` `windows` run `49790625607` - Windows x64 success (restore before
     shutdown ordering compiles).
   - `f48c6f6` all-job run `49793425552` - Regression checks, Windows x64,
     Android arm64-v8a and Collect artefacts all success.

## 1.0.33 - the polish fixes of the 1.0.27 review ship

Build run `49798452968` (head `b0908e6`, `only=all`) four jobs green. Release
`484803447` (`https://github.com/skykov/gate-dist/releases/tag/v1.0.33`):
`Gate-1.0.33-windows-x64.zip` 29,908,835 B sha256 `e276cf49...40a4`,
`gate-1.0.33-android-arm64-v8a.apk` 20,859,208 B sha256 `3f30f654...a179`,
`Gate-Setup-1.0.33-x64.exe` 21,298,128 B sha256 `7a461ac4...99d1`.
Deployed from `/tmp/gate-final-49798452968` (`DEPLOY_OK`, backup
`/srv/gate-backups/gate-1.0.33-before-49798452968`). Public read-back on the
origin: latest.json 1.0.33 (792 B), zip/apk size + sha match, notes
`/notes/1.0.33/` 4,032 B, `/geo/cn.dat` 238,553 B, pool 200 (404 nodes,
commit `e68c678f`), gate-dist.service active. Evidence files:
`D:\DSH_Desktop_Work\_release\gate-1.0.33\public-verification.txt` and
`package-verification.json`.

Contents since 1.0.32: the HTTP/3 and HTTP/2 connect stages are separate
strings in 21 locales (`98b3aba`); a failed connect restores the system proxy
before the loopback listener shuts down and logs a restore error
(`f48c6f6`); the current-user proxy restore stays armed until the registry
write succeeds (`2fa6381`); the network-quality trace tests and the
`connection_presentation.dart` analyze entry run in CI (`6ca643c`).

## 1.0.34 - the update check ignores a dead proxy and retries once

Build run `49814968338` (head `ca8aff4`, `only=all`) four jobs green. Release
`484930378` (`https://github.com/skykov/gate-dist/releases/tag/v1.0.34`):
`Gate-1.0.34-windows-x64.zip` 29,909,387 B sha256 `b032913f...946ec`,
`gate-1.0.34-android-arm64-v8a.apk` 20,859,280 B sha256 `378cf9ff...238a6`,
`Gate-Setup-1.0.34-x64.exe` 21,299,963 B sha256 `cde949c2...f1545`.
Deployed from `/tmp/gate-final-49814968338` with a light backup (the origin
volume hit 100% on the full-backup deploy; `/srv/gate-backups/
gate-1.0.34-before-49814968338` holds only `latest.json` and
`notes/index.html`, 16 KiB). Public read-back: latest.json 1.0.34 (792 B),
zip/apk size + sha match, notes `/notes/1.0.34/` 3,824 B, `/geo/cn.dat`
238,553 B, gate-dist.service active.

Contents since 1.0.33: the update client skips ambient proxy variables
(`.no_proxy()`, `78eee0f`); a failed manifest fetch is retried once when the
error is a connect failure or a timeout, and the GUI update check allows 45 s
(`ca8aff4`); the update-check failure copy in four locales says "update
server" instead of GitHub (`78eee0f`).

The bump script left `apps/gate_gui/pubspec.yaml` at `1.0.33+33` - repaired
in 1.0.35.

## 1.0.35 - the update check asks for IPv4 first

Build run `49830654743` (head `ae37faf`, `only=all`) four jobs green. Release
`485042529` (`https://github.com/skykov/gate-dist/releases/tag/v1.0.35`):
`Gate-1.0.35-windows-x64.zip` 29,912,673 B sha256 `ba80b3ab...55439`,
`gate-1.0.35-android-arm64-v8a.apk` 20,861,044 B sha256 `da834138...8f5933`,
`Gate-Setup-1.0.35-x64.exe` 21,299,526 B sha256 `6ea3e16a...0e64a5`.
Deployed from `/tmp/gate-final-49830654743` with the light backup
`/srv/gate-backups/gate-1.0.35-before-49830654743` (`DEPLOY_OK`). Public
read-back on the origin: latest.json 1.0.35 (792 B), zip/apk size + sha
match, notes `/notes/1.0.35/` 3,115 B, `/geo/cn.dat` 238,553 B, pool 200
(374 nodes, commit `48466aa3`, generated 2026-12-16T15:40:24Z),
gate-dist.service active. `Gate.exe` in the zip reports
`FileVersion=1.0.35+35` (the pubspec repair landed).

Contents since 1.0.34: `UpdateChecker` installs `Ipv4FirstResolver` on its
client (`91c0f39`); when the host has any IPv4 address only those are
handed to the connector, so the Happy Eyeballs race can no longer pick the
IPv6 edge. Tests: `cargo test -p gate-core --lib update::` 15 passed,
`tool/tests/test_gate_update_proxy_bypass.py` asserts the resolver.

Field data after 1.0.35, measured from this machine with a dead
`HTTPS_PROXY` (port 7899) against the 1.0.35 engine: 6 of 10 probes
succeeded (`update: {}`), 3 failed with `UPDATE_CHECK_NETWORK`, 1 failed
with `error decoding response body`. `curl --noproxy '*'` to
`https://dl.903333.xyz/latest.json`: both Cloudflare A addresses
(`172.67.218.87`, `104.21.24.109`) sometimes time out on connect or
return 0 bytes after TLS; no TUN adapter is present, so the loss is on the
local egress path. The retries and the IPv4 preference reduce the failure
rate; they do not remove it. A mirror fallback (`GITHUB_MANIFEST_ENDPOINT`)
is the next lever if it needs to be stronger.

## 1.0.36 - the update check falls back to the ambient proxy

Build run `49884219704` (head `dd526cb`, `only=all`) four jobs green. Release
`485376212` (`https://github.com/skykov/gate-dist/releases/tag/v1.0.36`):
`Gate-1.0.36-windows-x64.zip` 29,915,665 B sha256 `c44e07c5...80d3c2`,
`gate-1.0.36-android-arm64-v8a.apk` 20,862,020 B sha256
`442aedf0...9232ff`, `Gate-Setup-1.0.36-x64.exe` 21,300,071 B sha256
`d866dd6d...90b2e`. Deployed from `/tmp/gate-final-49884219704` with the
light backup `/srv/gate-backups/gate-1.0.36-before-49884219704`. Public
read-back: latest.json 1.0.36 (792 B), zip/apk size + sha match, notes
`/notes/1.0.36/` 3,115 B, pool 200 (406 nodes, commit `8e1bc737`, generated
2026-12-16T19:50:23Z), `/geo/cn.dat` 238,553 B, gate-dist.service active.

Contents since 1.0.35 (`9e39b0f`): the update client asks the origin host
directly first (`no_proxy()`, `Ipv4FirstResolver`, connect timeout 5 s,
request timeout 10 s) and, only when that request failed on connect, timeout
or a body read, asks again through the ambient proxy (`proxy_client`, built
by the shared `update_client_builder`). The direct error is the one reported
when both fail. `tool/tests/test_gate_update_proxy_bypass.py` has 6 tests,
`cargo test -p gate-core --lib update::` 15 passed.

Field observation behind the next item: the published manifest points every
artifact at the GitHub release (`--mirror-base`), and the GUI downloader
opens exactly that URL with no second host. On this machine a direct GitHub
asset download is dead (`http=000`, 0 bytes in 10 s) while the manifest and
`https://dl.903333.xyz/files/<name>` answer directly at ~3.6 MB/s (5.6 MB/s
through the local proxy) - checking for an update works and downloading it
would fail.

## 1.0.37 - the update card, the error copy and the notes page agree

- A manual "check for updates" that fails while a verified download is ready
  no longer demotes the card from ready to available.
  `_updatePhaseAfterFailedCheck` (`apps/gate_gui/lib/state/app_controller.dart`)
  keeps `ready` when `updateResult?.available == true && downloadedUpdatePath != null`,
  and both failure branches of `_checkForUpdates` use it. Test:
  `apps/gate_gui/test/audit_cleanup_test.dart` "a failed re-check keeps a
  verified download installable"; that file is now in the CI Flutter
  regression list (`flutter test ... test/audit_cleanup_test.dart`).
- The six `update_check_*` messages no longer name GitHub; all 21 locales in
  `apps/gate_gui/lib/core/l10n/update_check.dart` say "update server" /
  "official release page".
- `tool/gate_release_notes.py` derives the origin host from the manifest
  `notes_url` (`origin_base`) and renders `<origin>/files/<name>` first with the
  GitHub mirror as a second link ("GitHub 镜像"); `tool/tests/test_gate_release_notes.py`
  asserts the order and that a row without an origin keeps the single link.

Release evidence (2026-12-17): commits `2ecb9d1` (fix) and `4e474d5` (bump
1.0.37, pubspec `1.0.37+37`); verify run `49902502059` success (the Flutter
log shows `test/audit_cleanup_test.dart` passing); build run `49903179591`
success on all four jobs. GitHub release id `485477966`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.37) holds five assets.
Packages: `Gate-1.0.37-windows-x64.zip` 29,916,673 B sha256
`06238037f1b3834086f4c11c92e75a821575a5c5ebab299aabfe3ef88e1384da`,
`gate-1.0.37-android-arm64-v8a.apk` 20,862,588 B sha256
`93453fe12bc3742d3aeccce019398d0cc010a0dc6737a707e99524b8236ae27d`,
`Gate-Setup-1.0.37-x64.exe` 21,301,815 B sha256
`16b879bc14cf7184f2ef5f7a1813f5ea628d87ecb901142094f26080b7056502`.
Deployed from `/tmp/gate-final-49903179591` with full backup
`/srv/gate-backups/gate-1.0.37-before-49903179591` (32 G free). Public
read-back: latest.json 1.0.37 (792 B), zip/apk size + sha match, notes
`/notes/1.0.37/` 4,003 B with the `dl.903333.xyz/files/...` links first,
pool 200 (408 nodes, commit `eb0b34e5`), `/geo/cn.dat` 238,553 B,
gate-dist.service active.

## 1.0.38 - a manual update check keeps to its own card

- A manual "check for updates" no longer runs through `_run`. It calls
  `_engine.checkForUpdates(manual: manual)` directly inside `_checkForUpdates`
  (`apps/gate_gui/lib/state/app_controller.dart`), so a failure now sets
  `updateError = userFacingError(strings, error)` and restores the phase with
  `_updatePhaseAfterFailedCheck` instead of raising `lastError`. Before this,
  the failure showed the red Home banner (`home_screen.dart` `_ErrorSlot`) and
  the Settings top banner while the update card itself stayed silent; the
  shared `busy` lock also disabled the connect control and the tray menu for
  the whole 45 s request timeout.
- The manual branch logs `GuiLog 'updateCheck' 'manual check failed: ...'`,
  applies a successful answer through `_applyUpdateResult`, then writes the
  same notice as before. The entry guard also stops while `_exitCleanup != null`.
- Tests: `apps/gate_gui/test/app_test.dart` ("automatic update failure stays
  silent and manual failure is visible") now asserts `lastError == null`,
  `updateError == update_check_failed`, `updatePhase == idle`, `busy == false`;
  `apps/gate_gui/test/audit_cleanup_test.dart` (CI list) adds "a failed manual
  check reports inside the update card, not on Home" and "an in-flight manual
  check leaves the connection control alone".

Release evidence (2026-12-17): commits `d043aa0` (fix) and `b9dee78` (bump
1.0.38, pubspec `1.0.38+38`); verify run `49916778891` success (the Flutter log
shows both new `audit_cleanup_test.dart` tests passing); build run
`49918434651` success on all four jobs. GitHub release id `485558749`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.38) holds five assets.
Packages: `Gate-1.0.38-windows-x64.zip` 29,913,485 B sha256
`2bfe2963e62040e13cbd18c4b5548a952bb2635dd231d6e9d349f6a1cc17a4ef`,
`gate-1.0.38-android-arm64-v8a.apk` 20,862,396 B sha256
`664437e10786583c914835093bf1e159d27c3950b52db47ce205ee5480ae0f54`,
`Gate-Setup-1.0.38-x64.exe` 21,301,923 B sha256
`f1fc3dc493f8a4cf6e3e63084ff06b395aa8fbda511387ffe7440e0b5acfc058`.
Deployed from `/tmp/gate-final-49918434651` with the light backup
`/srv/gate-backups/gate-1.0.38-before-49918434651`. Public read-back:
latest.json 1.0.38 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.38/` 3,386 B, pool 200 (495 servers, commit
`f46b5780`, generated 2026-12-16T22:40:31Z), `/geo/cn.dat` 238,553 B,
gate-dist.service active, host sha matched.

## 1.0.39 - a failed install stays in the update card

- `installDownloadedUpdate()` used to copy `lastError` into `updateError` and
  leave `lastError` in place, so a failed install showed the same message
  three times: the red banner on Home, the Settings top banner and the update
  card. Now the message is moved (`final failure = lastError; lastError = null;
  updateError = failure;`), so only the update card reports the failure.
- Test: `apps/gate_gui/test/audit_cleanup_test.dart` adds "a failed install
  keeps its message in the update card" (`installUpdateError =
  UPDATE_INSTALL_LAUNCH_FAILED`; asserts `updatePhase == available`,
  `updateError != null`, `lastError == null`, `downloadedUpdatePath == null`).

Release evidence (2026-12-17): commit `b402ce5` (fix), `4f33bac` (bump 1.0.39,
pubspec `1.0.39+39`); build run `49925500750` success on all four jobs
(Regression checks, Windows x64, Android arm64-v8a, Collect artefacts).
GitHub release id `485591364`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.39) holds five assets.
Packages: `Gate-1.0.39-windows-x64.zip` 29,914,170 B sha256
`cea651795d24e38d1ddbac9e26ec9e15661a4dc06af921243f7a80db007fddd1`,
`gate-1.0.39-android-arm64-v8a.apk` 20,862,020 B sha256
`0d37fa66405379ed7afebff7e28cea049a3826e03f9e1b131fa7b3d7df5b771a`,
`Gate-Setup-1.0.39-x64.exe` 21,300,228 B sha256
`35c28e8cf53c746cf995d60e280acf633ab7695e358744ef415619ad3686d021`.
Deployed from `/tmp/gate-final-49925500750` with the light backup
`/srv/gate-backups/gate-1.0.39-before-49925500750`. Public read-back:
latest.json 1.0.39 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.39/` 3,386 B, pool 200 (499 servers, commit
`5db3dee7`, generated 2026-12-16T23:10:21Z), `/geo/cn.dat` 238,553 B,
gate-dist.service active, host sha matched.

## 1.0.40 - a verified download survives a restart

- Closing Gate after an update was downloaded and verified used to throw the
  package away from the update card: the next check started from `available`
  and asked for the same download again, even though the file still sat in
  the update cache under its announced name and size.
- `UpdateDownloader.cachedPackage(package)` returns the cached file when it
  exists with the announced size (`verifyUpdatePackage` still checks the
  digest in the engine). `AppController._recoverCachedUpdate` runs after the
  manifest announces a newer version: a file that verifies turns the card
  straight to `ready` with `downloadedUpdatePath` set; a file that fails
  verification is logged as `updateCheck` "cached update package rejected" and
  discarded, and the card simply offers the download again.
- Tests: `apps/gate_gui/test/audit_cleanup_test.dart` adds "a package left in
  the cache by an earlier run is ready again" and "a cache file that no longer
  verifies is discarded quietly".

Release evidence (2026-12-17): commit `74ace7e` (fix), `8f44ec6` (bump 1.0.40,
pubspec `1.0.40+40`); verify run `49935786848` success; build run
`49936348553` success on all four jobs (Regression checks, Windows x64,
Android arm64-v8a, Collect artefacts). GitHub release id `485645683`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.40) holds five assets.
Packages: `Gate-1.0.40-windows-x64.zip` 29,918,833 B sha256
`5c1278ffca5d044f22b1b5b5ae5d13ffe0d8d446ab42c99d8d83c256d193d157`,
`gate-1.0.40-android-arm64-v8a.apk` 20,863,492 B sha256
`02e74e63cfbc8748882d900c18e03ffef51c2073a680596e92eb10665066309d`,
`Gate-Setup-1.0.40-x64.exe` 21,301,870 B sha256
`cfb2a939fececf7a18c00fd3f0c638f0c958cf7e7a914045fb04ee9b45c13af7`.
Deployed from `/tmp/gate-final-49936348553` with the light backup
`/srv/gate-backups/gate-1.0.40-before-49936348553`. Public read-back:
latest.json 1.0.40 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.40/` 3,386 B with the `dl.903333.xyz/files/` links
first and the GitHub mirror next, pool 200 (495 servers, commit `89f26a23`,
generated 2026-12-17T00:20:23Z), `/geo/cn.dat` 238,553 B, gate-dist.service
active, host sha matched.

## 1.0.41 - the tray speaks the same chain headline as the home card

- The tray menu status and badge used to read the connection phase
  (`ConnectionPresentation.of(snapshot.phase)`), while the Home hero switches
  to the chain sentences (`ChainHomeStatus`) as soon as a chain exit is
  enabled. With an enabled chain the two surfaces could disagree (for example
  the card saying "Connecting" while the tray said "Connecting over HTTP/3").
- `platform_shell_bridge.dart` now shares one derivation with Home:
  `trayHomeStatus(controller)` builds the same `ChainHomeStatus.of(...)`, and
  `trayStatus(strings, controller)` / `trayStatusBadge(controller)` follow the
  chain label and tone when it `drivesHome`, falling back to the connection
  presentation otherwise. `trayBadge(phase)` keeps its old behaviour through
  the shared `_badgeFor`.
- Tests: `apps/gate_gui/test/connection_notice_test.dart` adds the group
  "tray status follows the Home headline" (enabled chain connecting /
  connected / error; idle enabled chain falls back to the connection phase;
  chain-off profile keeps the connection presentation). That file is now part
  of the CI Flutter regression list, and `flutter analyze` also covers
  `lib/services/platform_shell_bridge.dart` and `lib/core/chain_home_status.dart`.

Release evidence (2026-12-17): commit `fa1ed00` (fix), `22f0496` (bump 1.0.41,
pubspec `1.0.41+41`); verify run `49942992153` success; build run `49943632408`
success on all four jobs (Regression checks, Windows x64, Android arm64-v8a,
Collect artefacts). GitHub release id `485676809`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.41) holds five assets.
Packages: `Gate-1.0.41-windows-x64.zip` 29,917,011 B sha256
`4861fdde733f72ea46450ef6a02dcc561f5d003f9d829c981e9fa7941b1c7912`,
`gate-1.0.41-android-arm64-v8a.apk` 20,863,328 B sha256
`66b3a59e24d2755abf98fcd6373333b2561d92d84e29bd486293121266ca2ac1`,
`Gate-Setup-1.0.41-x64.exe` 21,305,337 B sha256
`c95e25958ff49e8e416efecdf59ea7c32c7cc93a15b9b1ecc506a100060b6348`.
Deployed from `/tmp/gate-final-49943632408` with the light backup
`/srv/gate-backups/gate-1.0.41-before-49943632408`. Public read-back:
latest.json 1.0.41 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.41/` 3,386 B, pool 200 (432 servers, commit
`2a3c6f00`, generated 2026-12-17T01:00:20Z), `/geo/cn.dat` 238,553 B,
gate-dist.service active, host sha matched.

## 1.0.42 - the caption lamp speaks the same status as the home ring

- The desktop window caption draws a small connection lamp next to the app
  name (`apps/gate_gui/lib/widgets/window_titlebar.dart`, `_ConnectionLamp`).
  It only knew `ConnectionPresentation.of(phase)`, so with an enabled chain exit
  it could paint the connection colour (for example caution while
  reconnecting) while the Home ring already followed `ChainHomeStatus`.
- `app.dart` now derives one presentation for the window chrome:
  `windowChromePresentation(ChromeView view)` builds the same
  `ChainHomeStatus.of(...)` inputs as the Home hero and returns the chain
  presentation when it `drivesHome`. `_WindowChrome` selects phase, locale,
  chain enabled, chain stage, gate stage, chain profile and gate server, and
  passes the result as `WindowFrameScaffold(presentation: ...)`.
  `WindowTitleBar` and `_ConnectionLamp` take an optional `presentation`; when
  it is null they keep the old phase-only behaviour.
- Tests: `apps/gate_gui/test/window_frame_test.dart` adds the case "the caption
  lamp follows the chain status when it drives Home" (reconnecting with an
  enabled idle chain resolves to the chain `connecting` brand presentation,
  chain-off keeps the connection `reconnecting` warning) and the widget test
  "the caption lamp paints the presentation it is handed". `window_frame_test.dart`
  joins the CI Flutter regression list.

Release evidence (2026-12-17): commit `9801636` (fix), `a0f1f2f` (bump 1.0.42,
pubspec `1.0.42+42`); verify run `49950336494` success (163 tests); build run
`49951241215` success on all four jobs. GitHub release id `485715263`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.42) holds five assets.
Packages: `Gate-1.0.42-windows-x64.zip` 29,917,347 B sha256
`18b0b549974211a14b13217dfb175072969b82d0666474001c747ce8696737ad`,
`gate-1.0.42-android-arm64-v8a.apk` 20,863,308 B sha256
`a366653fc33ad8682bafd340a1248e2d427a5c5b729751e10f19bd2d20ce7385`,
`Gate-Setup-1.0.42-x64.exe` 21,302,771 B sha256
`42bbbdbdb1dde59957d117b9255a493644e2a0827a28a510ea62f2c1e79d4506`.
Deployed from `/tmp/gate-final-49951241215` with the light backup
`/srv/gate-backups/gate-1.0.42-before-49951241215`. Public read-back:
latest.json 1.0.42 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.42/` 3,386 B, pool 200 (433 servers, commit
`4fb2c513`, generated 2026-12-17T01:50:16Z), `/geo/cn.dat` 238,553 B,
gate-dist.service active, host sha matched.

## 1.0.43 - the diagnostics run header follows the chain status

- The "Run diagnostics" header pill (`DiagnosticRunPanel` trailing
  `InlineStatus`) read only `ConnectionPresentation.of(phase)`. With an enabled
  chain exit the Home ring, tray and caption lamp already follow
  `ChainHomeStatus`, while this header could still say "Reconnecting" on the
  warning tone.
- `apps/gate_gui/lib/widgets/diagnostics/diagnostic_run_panel.dart` now selects
  the chain fields (enabled, chain/gate stage, current profile, gate server)
  and builds one `diagnosticRunStatus(...)` from the same `ChainHomeStatus.of`
  inputs as Home. The pill label, tone and icon follow the chain presentation
  when it `drivesHome`; chain-off keeps the phase wording. The icon mapping
  matches the old per-phase one (danger -> circleX, steady -> circleCheck,
  otherwise circle), so chain-off rendering is unchanged.
- Tests: new `apps/gate_gui/test/diagnostic_run_panel_test.dart` covers
  connecting/reconnecting chain -> brand "Connecting", chain stage error ->
  danger, connected chain over a degraded phase -> warning with the check, and
  chain-off phase wording/icons. The file joins the CI Flutter regression list
  and `flutter analyze` also covers `diagnostic_run_panel.dart`.

Release evidence (2026-12-17): commit `85fe3e1` (fix), `2a416c4` (bump 1.0.43,
pubspec `1.0.43+43`); verify run `49958770541` success (167 tests); build run
`49959215647` success on all four jobs. GitHub release id `485762276`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.43) holds five assets.
Packages: `Gate-1.0.43-windows-x64.zip` 29,920,450 B sha256
`509a7f0c4895722d7847f3bcc1fa564e8f1921c5e6d5ece8605ae09d62fbac7d`,
`gate-1.0.43-android-arm64-v8a.apk` 20,864,136 B sha256
`0244d7df697fa61d3f34e65ee552d083b5dae15aaa49e43f27a730aa8cf36bb9`,
`Gate-Setup-1.0.43-x64.exe` 21,304,141 B sha256
`88f096013eff48f4d5c1e950ede422c647b61643d7da0a4d6c69a3215a0b053f`.
Deployed from `/tmp/gate-final-49959215647` with the light backup
`/srv/gate-backups/gate-1.0.43-before-49959215647`. Public read-back:
latest.json 1.0.43 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.43/` 3,386 B, pool 200 (437 servers, commit
`a9c41452`, generated 2026-12-17T02:50:49Z), `/geo/cn.dat` 238,553 B,
gate-dist.service active, host sha matched.

## 1.0.44 - the desktop connection notices speak the chain headline

- The desktop tray notifications (`connectionNoticeText`) titled the
  interrupted, failed and restored notices with `strings.get('reconnecting')`,
  `'error'` and `'connected'`. When an enabled chain exit drives the Home
  headline, the tray status, the caption lamp and the diagnostics header
  already show the chain sentence, while the notification title still used the
  connection phase wording.
- `apps/gate_gui/lib/services/platform_shell_bridge.dart` now passes
  `chainStatus: trayHomeStatus(_controller)` into `connectionNoticeText`, and
  the function takes an optional `ChainHomeStatus? chainStatus`; the title
  follows `chainStatus.label(strings)` when `chainStatus.drivesHome`, otherwise
  keeps the phase key. The body and the Kill Switch suffix are unchanged.
- Cleanup in the same change: `ConnectionNoticeTracker.update` dropped its
  unused `killSwitchArmed` parameter (the Kill Switch line only follows the
  native `killSwitchState == 'active'`); the test helper lost its `armed`
  argument and the Kill Switch test is now "Kill Switch blocking follows the
  native active state".
- Tests: `apps/gate_gui/test/connection_notice_test.dart` adds "notification
  titles follow the chain status that drives Home" covering a reconnecting
  chain, a chain error stage, a connected chain stage, and an idle enabled
  chain falling back to the phase title.

Release evidence (2026-12-17): commits `e1f7c32` (fix), `5d31bef`,
`7f5cae0`, `bcd4ace` (test fixture stages), `036d7fb` (bump 1.0.44, pubspec
`1.0.44+44`); verify run `49968117062` success (168 tests); build run
`49968706758` success on all four jobs. GitHub release id `485818173`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.44) holds five assets.
Packages: `Gate-1.0.44-windows-x64.zip` 29,918,658 B sha256
`2f0c3fd86d056553cb61d3f922298c10c8b79fb6815d8c229fe1cb68f8e0df5a`,
`gate-1.0.44-android-arm64-v8a.apk` 20,863,528 B sha256
`747044efce5073674f55a4d5b238e2ebc6e675919d1d022184564c4d89d9a6e1`,
`Gate-Setup-1.0.44-x64.exe` 21,304,317 B sha256
`552abace773a3a25a4ba961a13a8d7c053dce1565162aa02d255a78266bb7d72`.
Deployed from `/tmp/gate-final-49968706758` with the light backup
`/srv/gate-backups/gate-1.0.44-before-49968706758`. Public read-back:
latest.json 1.0.44 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.44/` 3,386 B, pool 200 (473 servers, commit
`fe121282`, generated 2026-12-17T04:00:26Z), `/geo/cn.dat` 238,573? no ->
238,553 B, gate-dist.service active, host sha matched.

## 1.0.45 - the home error banner asks where the message came from

- `_ErrorSlot` in `apps/gate_gui/lib/screens/home_screen.dart` decided that a
  banner belonged to a failed connection from `snapshot.phase ==
  ConnectionPhase.error` alone. When another operation failed while the tunnel
  was down (for example a license write or a preferences reset), its message
  lost its own `error_generic` title, gained the Diagnostics action and was
  labelled as a connection failure.
- `AppController` now exposes `lastErrorIsConnection` (the same
  `_lastErrorFromConnection` flag that already drives `visibleNotice`,
  `clearError` and the connection banner). The home selector uses that flag
  together with the error phase, so a connection failure keeps the snapshot
  titleless banner with the Diagnostics button, while an unrelated failure
  keeps its own title and no Diagnostics action.
- Tests: `apps/gate_gui/test/home_error_diagnostics_test.dart` now drives the
  connection failure through `EngineSnapshot(phase: error, errorCode:
  'ALL_TRANSPORTS_FAILED')` and adds "another operation keeps its own title on
  a failed connection"; `apps/gate_gui/test/mobile_home_test.dart` updates its
  "home error banner names only connection failures" case to the same snapshot
  path. Both files joined the CI Flutter test list.

Release evidence (2026-12-17): commits `3671e1c` (fix), `bf64508` (bump
1.0.45, pubspec `1.0.45+45`); verify run `49979421356` success;
build run `49980010652` success on all four jobs. GitHub release id `485876864`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.45) holds five assets.
Packages: `Gate-1.0.45-windows-x64.zip` 29,919,551 B sha256
`378c18355a8d70191c879831691618bc2ada78df557386b1297587e8f6b2b12b`,
`gate-1.0.45-android-arm64-v8a.apk` 20,864,060 B sha256
`641d52ae14598142817f2951e3b2cd69f309a613d4222b18df298d99ccdbf288`,
`Gate-Setup-1.0.45-x64.exe` 21,304,766 B sha256
`3ea8fe619ed636947499c2da4d3b4418cfc4b9580e7e5fcc29dea79105328a7a`.
Deployed from `/tmp/gate-final-49980010652` with the light backup
`/srv/gate-backups/gate-1.0.45-before-49980010652`. Public read-back:
latest.json 1.0.45 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.45/` 3,386 B, pool 200 (417 servers, commit
`c8ca9b58`, generated 2026-12-17T05:20:54Z), `/geo/cn.dat` 238,553 B,
gate-dist.service active, host sha matched.

## 1.0.46 - Android install failures name their own repair

- The Android update installer reports five distinct failures
  (`UPDATE_INSTALL_SESSION_FAILED`, `UPDATE_INSTALL_PERMISSION_UNAVAILABLE`,
  `UPDATE_INSTALL_PERMISSION_DENIED`, `UPDATE_INSTALL_IN_PROGRESS`,
  `UPDATE_INSTALL_CANCELLED`), but the GUI only mapped
  `UPDATE_INSTALL_LAUNCH_FAILED`. Every other install failure fell through to
  `operation_failed`, so the update card offered "Retry" for a missing
  permission and hid why the install stopped.
- `apps/gate_gui/lib/core/user_facing_errors.dart` now maps the four
  permission/session codes to dedicated `diag_fail_UPDATE_INSTALL_*` keys with
  their own remedy (`UPDATE_INSTALL_PERMISSION_UNAVAILABLE`/`DENIED` ->
  `diag_fix_allow_install_permission`, `SESSION_FAILED`/`IN_PROGRESS` ->
  `diag_fix_retry`, `CANCELLED` -> `diag_fix_none`). All 21 locale catalogs in
  `apps/gate_gui/lib/core/l10n/` carry the five titles plus
  `diag_fix_allow_install_permission`; `test_failure_code_coverage.py` needed
  no change because the codes were already thrown from Dart.
- Tests: `apps/gate_gui/test/user_facing_errors_test.dart` remedies table lists
  every new code with its non-generic title and remedy; the Android handoff
  failure test in `apps/gate_gui/test/app_test.dart` expects the permission
  title and `diag_fix_allow_install_permission`.
- Release discipline (user request of 2026-12-17): `docs/RELEASE_COMPATIBILITY.md`
  records the rules this repository now follows - never delete older
  `files/`/`notes/<ver>/` entries or GitHub releases, keep `latest.json`
  schema additive, leave existing clients time to upgrade and only notify,
  back up the files a deploy replaces, and verify that previous versions still
  answer before calling a release done. The public read-back run on the origin
  now also checks 1.0.45, 1.0.36 and 1.0.10 and lists the backups kept.

Release evidence (2026-12-17): commits `353566b` (fix), `8b1fcf5` (release
compatibility doc), `ee374e4` (bump 1.0.46, pubspec `1.0.46+46`); verify run
`49989871820` success; build run `49992332973` success on all four jobs.
GitHub release id `485951527`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.46) holds five assets.
Packages: `Gate-1.0.46-windows-x64.zip` 29,925,688 B sha256
`b173b1cd732a08a4e463e4e94e2d299e26b7660d7fc3ebb8de88c97c316a1d00`,
`gate-1.0.46-android-arm64-v8a.apk` 20,868,844 B sha256
`71c0efa3ebb1c93b0805724c02662e0480d858220361371fbae6918ee5111231`,
`Gate-Setup-1.0.46-x64.exe` 21,307,182 B sha256
`ee7d51dfd23da77996a6c2ad2c7a9056869fca8e54d07ba881e0e3f41fc66b52`.
Deployed from `/tmp/gate-final-49992332973` with the light backup
`/srv/gate-backups/gate-1.0.46-before-49992332973`. Public read-back:
latest.json 1.0.46 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.46/` 3,386 B, zip header immutable HIT, pool 200
(470 servers, commit `efffd44e`, generated 2026-12-17T06:50:19Z),
`/geo/cn.dat` 238,553 B, gate-dist.service active, host sha matched. Older
releases stayed valid: 1.0.45 (notes 3,386 B; zip 29,919,551 B; apk
20,864,060 B; setup 21,304,766 B), 1.0.36 (notes 3,115 B; zip 29,915,665 B;
apk 20,862,020 B; setup 21,300,071 B) and 1.0.10 (notes 3,584 B; zip
29,788,782 B; apk 20,783,340 B; setup 21,516,799 B) all answered HTTP 200,
and every backup from 1.0.33 onwards remains under `/srv/gate-backups/`.

## 1.0.47 - a failed disconnect leaves the verified update ready

- `installDownloadedUpdate()` closes the tunnel before installing a desktop
  update. When the disconnect threw or the engine reported anything other than
  `disconnected`, the method still failed with `UPDATE_DISCONNECT_FAILED`, but
  the failure path only kept the downloaded package on Linux: every other
  platform discarded the verified file and dropped the card back to
  "available", forcing another ~30 MB download for a transient connection
  state. The same code also had no dedicated copy and fell through to
  `operation_failed`.
- `apps/gate_gui/lib/core/user_facing_errors.dart` maps `UPDATE_DISCONNECT_FAILED`
  to `diag_fail_UPDATE_DISCONNECT_FAILED` with the retry remedy; all 21 locale
  catalogs carry the title.
- `apps/gate_gui/lib/state/app_controller.dart` records whether the install
  attempt failed while closing the connection (`disconnectFailed`) and keeps
  `updatePhase == ready` with the verified file intact in that case, so the
  next install tap retries from the package already on disk. Other install
  failures keep their previous behaviour.
- Tests: `apps/gate_gui/test/user_facing_errors_test.dart` remedies table lists
  `UPDATE_DISCONNECT_FAILED`; `apps/gate_gui/test/audit_cleanup_test.dart` adds
  "a verified package stays ready when closing the connection fails"
  (`StuckConnectionEngine` returns a still-connected snapshot from disconnect,
  the test expects `downloadedUpdatePath` unchanged, phase `ready`, and the
  disconnect title in `updateError`).

Release evidence (2026-12-17): commits `3ba57ae` (fix), `725ffcd` (bump 1.0.47,
pubspec `1.0.47+47`); verify run `50002408354` success (187 Flutter tests,
`flutter analyze --no-pub` clean); build run `50003215115` success on all four
jobs. GitHub release id `486023183`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.47) holds five assets.
Packages: `Gate-1.0.47-windows-x64.zip` 29,927,182 B sha256
`1386ff553377d5842dce14c3b056e51c89e891736c139a693d24ba45e39000f4`,
`gate-1.0.47-android-arm64-v8a.apk` 20,869,736 B sha256
`d32775bfe601dc4896396f692f10298a97c5186b849a29c5e761b17584a568af`,
`Gate-Setup-1.0.47-x64.exe` 21,306,102 B sha256
`12becca7b3b249c2af0c1718091d2468d9701436a8eb3050aab8160c9a35b1f0`.
Deployed from `/tmp/gate-final-50003215115` with the light backup
`/srv/gate-backups/gate-1.0.47-before-50003215115`. Public read-back:
latest.json 1.0.47 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.47/` 3,386 B, zip header immutable HIT, pool 200
(475 servers, commit `6340c60f`, generated 2026-12-17T08:10:15Z),
`/geo/cn.dat` 238,553 B, gate-dist.service active, host sha matched. Older
releases stayed valid: 1.0.46 (notes 3,386 B; zip 29,925,688 B; apk
20,868,844 B; setup 21,307,182 B), 1.0.36 (notes 3,115 B; zip 29,915,665 B;
apk 20,862,020 B; setup 21,300,071 B) and 1.0.10 (notes 3,584 B; zip
29,788,782 B; apk 20,783,340 B; setup 21,516,799 B) all answered HTTP 200,
and every backup from 1.0.33 onwards remains under `/srv/gate-backups/`.

## 1.0.48 - the profiles banner stops stacking its notice on a failure

- `apps/gate_gui/lib/widgets/profiles_status.dart` read `app.lastNotice`
  directly, while every other screen reads `AppController.visibleNotice`:
  a connection failure already explains itself in the warning banner, so the
  connection notice that led up to it is not stacked on top of the same event.
  The Profiles and Profiles Hub screens therefore showed both the failure and
  the stale notice. The banner now uses `app.visibleNotice`.
- `apps/gate_gui/test/profiles_notice_banner_test.dart` is new: the notice
  shows by itself; an `ALL_TRANSPORTS_FAILED` error snapshot hides it and
  shows the failure instead; `clearError()` brings the notice back.
  `.github/workflows/gate-build.yml` runs the new test and analyzes
  `lib/widgets/profiles_status.dart`.

Release evidence (2026-12-17): commits `c2c2e60` (fix), `8adfb66` (bump 1.0.48,
pubspec `1.0.48+48`); verify run `50013151580` success (Regression checks; the
first run `50012424763` failed on the new widget test because the snapshot
setter does not notify listeners, and the test now re-pumps the tree); build
run `50014390918` success on all four jobs. GitHub release id `486108589`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.48) holds five assets.
Packages: `Gate-1.0.48-windows-x64.zip` 29,925,472 B sha256
`760ca7ae67daa2d873ce3edd04c262c1a911b6b7b543351d68f9daa2002320a6`,
`gate-1.0.48-android-arm64-v8a.apk` 20,869,624 B sha256
`ea405b47d510ec3a7eba6fd15cd47e878a482f8a74a11da4194e754ee083b234`,
`Gate-Setup-1.0.48-x64.exe` 21,307,265 B sha256
`fa589303a7e0bef1d5b8258fab12a8b505d1fad940ba9303eb063e0b61c4d48d`.
Deployed from `/tmp/gate-final-50014390918` with the light backup
`/srv/gate-backups/gate-1.0.48-before-50014390918`. Public read-back:
latest.json 1.0.48 (792 B, no-store DYNAMIC), zip/apk HTTP 200 size + sha
match, notes `/notes/1.0.48/` 3,386 B, zip header immutable HIT, pool 200
(495 servers, commit `3eb235cd`, generated 2026-12-17T09:20:52Z),
`/geo/cn.dat` 238,553 B, gate-dist.service active, host sha matched. Older
releases stayed valid: 1.0.47 (notes 3,386 B; zip 29,927,182 B; apk
20,869,736 B; setup 21,306,102 B), 1.0.36 (notes 3,115 B; zip 29,915,665 B;
apk 20,862,020 B; setup 21,300,071 B) and 1.0.10 (notes 3,584 B; zip
29,788,782 B; apk 20,783,340 B; setup 21,516,799 B) all answered HTTP 200,
and every backup from 1.0.33 onwards remains under `/srv/gate-backups/`.

## 1.0.49 - the Android installer names how the system install ended

- `apps/gate_gui/android/app/src/main/kotlin/xyz/gate/vpn/AndroidUpdateInstaller.kt`
  and `MainActivity.kt`: the system install receiver now reports a structured
  `code` next to `success` and `message` on `updateInstallFinished`, and the
  pending terminal result persists it (`TERMINAL_CODE`). `STATUS_FAILURE_ABORTED`
  maps to `UPDATE_INSTALL_CANCELLED`; a pending confirmation the activity could
  not open maps to `UPDATE_INSTALL_CONFIRM_UNAVAILABLE`; anything else stays
  unnamed and keeps the generic text.
- `apps/gate_gui/lib/services/platform_shell_bridge.dart` forwards the code and
  `apps/gate_gui/lib/state/app_controller.dart` `noteUpdateInstallFinished`
  resolves it through `userFacingFailure`, so the update card shows the failure
  title and its repair instead of "operation_failed".
- `apps/gate_gui/lib/core/user_facing_errors.dart` maps
  `UPDATE_INSTALL_CONFIRM_UNAVAILABLE` to `diag_fix_download_update_again` and
  names `UPDATE_INSTALL_CANCELLED` `diag_fix_none`. New locale key
  `diag_fail_UPDATE_INSTALL_CONFIRM_UNAVAILABLE` in all 21 locales.
- Tests: `apps/gate_gui/test/audit_cleanup_test.dart` covers a cancelled system
  install and an unnamed one; `user_facing_errors_test.dart` lists the new
  remedies row.

Release evidence (2026-12-17): commit `f697be2` (fix), `80c24c6` (bump 1.0.49,
pubspec `1.0.49+49`); verify run `50030485967` success; build run `50031345932`
success on all four jobs (Android compiled the Kotlin changes). GitHub release
id `486215993` (https://github.com/skykov/gate-dist/releases/tag/v1.0.49) holds
five assets. Packages: `Gate-1.0.49-windows-x64.zip` 29,926,685 B sha256
`3478378ae962525b0564a4ace56a96badd238dc481c2fa8a7e60e6bd6980d638`,
`gate-1.0.49-android-arm64-v8a.apk` 20,870,428 B sha256
`d967c5d95392230bb960ff32c4d4567fa2ad15d7e7e207c1d7f93b220e7bdb25`,
`Gate-Setup-1.0.49-x64.exe` 21,308,510 B sha256
`982dd479d0325feccd935c304429c3fe1b7b324308d9ca42069ad3c91f339491`.
Deployed from `/tmp/gate-final-50031345932` with the light backup
`/srv/gate-backups/gate-1.0.49-before-50031345932`. Public read-back:
zip/apk/setup sha matched the host, notes `/notes/1.0.49/`, pool 200
(497 servers, commit `19db2412`, generated 2026-12-17T10:50:17Z),
`/geo/cn.dat` 238,553 B, gate-dist.service active. Older releases stayed
valid: 1.0.48 (notes 3,386 B; zip 29,925,472 B; apk 20,869,624 B; setup
21,307,265 B), 1.0.36 and 1.0.10 all answered HTTP 200, and every backup from
1.0.33 onwards remains under `/srv/gate-backups/`.

## 1.0.50 - account setup failures say what the engine refused

- `apps/gate_gui/lib/core/user_facing_errors.dart`: the engine's account setup
  codes now resolve onto named copy instead of `operation_failed`:
  `REGISTRATION_FAILED` and `ZERO_TRUST_REGISTRATION_FAILED` -> `onboarding_failed`;
  `INVALID_LICENSE_KEY` -> `license_invalid`;
  `ZERO_TRUST_LOGIN_REQUIRED` -> `zero_trust_reauthenticate`;
  `ZERO_TRUST_LOGIN_EXPIRED` -> `zero_trust_login_expired`;
  `ZERO_TRUST_LOGIN_DENIED` -> `zero_trust_login_denied`;
  `ZERO_TRUST_CONTRACT_CHANGED` -> `zero_trust_contract_changed`;
  `ZERO_TRUST_CALLBACK_INVALID` -> `zero_trust_callback_invalid`;
  `ZERO_TRUST_LOCAL_COMMIT_FAILED`, `INITIAL_IDENTITY_COMMIT_FAILED` and
  `INITIAL_IDENTITY_REPAIR_REQUIRED` -> `identity_setup_failed`;
  `INITIAL_IDENTITY_SUPERSEDED` -> `onboarding_interrupted`.
- Four new locale keys in all 21 locales (main catalogue):
  `license_invalid`, `zero_trust_login_denied`, `zero_trust_login_expired`,
  `zero_trust_contract_changed`; the rest reuse existing onboarding copy.
- Tests: `apps/gate_gui/test/user_facing_errors_test.dart` gains
  `account setup failures name the answer the engine gave`, checking all 12
  codes against every locale catalogue.

Release evidence (2026-12-17): commit `141ae95` (fix), `bbf039f` (bump 1.0.50,
pubspec `1.0.50+50`); verify run `50050272841` success (191 tests, analyze
clean); build run `50051166711` success on all four jobs. GitHub release id
`486358239` (https://github.com/skykov/gate-dist/releases/tag/v1.0.50) holds
five assets. Packages: `Gate-1.0.50-windows-x64.zip` 29,932,843 B sha256
`91c82382ee4444f88ac5ad16979a641dacbf82a28fd0ff2d351d176f1fabe938`,
`gate-1.0.50-android-arm64-v8a.apk` 20,874,548 B sha256
`30c2b04dc14af9b34c43c3974bc19b18f5d990544c462f90a54fdb97af243691`,
`Gate-Setup-1.0.50-x64.exe` 21,310,647 B sha256
`664128f240eab5de301a4b6fa215377d3410a0949c7e8619d6ff9f2ba792c846`.
Deployed from `/tmp/gate-final-50051166711` with backup
`/srv/gate-backups/gate-1.0.50-before-50051166711`. Public read-back:
zip/apk/setup sha matched the host, about 792 B no-store manifest, notes
`/notes/1.0.50/` 3,386 B, pool 200 (467 servers, commit `db1a7ef4`, generated
2026-12-17T12:50:40Z), `/geo/cn.dat` 238,553 B, gate-dist.service active.
Older releases stayed valid: 1.0.49 (notes 3,386 B; zip 29,926,685 B; apk
20,870,428 B; setup 21,308,510 B), 1.0.48, 1.0.47, 1.0.46, 1.0.45, 1.0.36 and
1.0.10 all answered HTTP 200, and every backup from 1.0.33 through 1.0.50
remains under `/srv/gate-backups/`.

## 1.0.51 - a failed update download names the failure, not its token

- `apps/gate_gui/lib/core/user_facing_errors.dart`: a failed update download
  showed `operation_failed [http_403]` / `operation_failed [size_mismatch]`.
  It now resolves onto named copy through the new
  `updateDownloadFailureCode(code)`: `size_mismatch`, `size_exceeded` and
  `size_truncated` -> `UPDATE_DOWNLOAD_SIZE_MISMATCH` with
  `diag_fix_download_update_again`; every other token -> `UPDATE_DOWNLOAD_FAILED`
  with `diag_fix_retry`. The downloader's specific token stays in the log.
- `apps/gate_gui/lib/state/app_controller.dart`: the `downloadUpdate` catch logs
  the failure with `GuiLog.instance.record('updateDownload', 'download failed',
  detail: error is UpdateDownloadException ? error.code : error)`.
- Two new locale keys in all 21 locales: `diag_fail_UPDATE_DOWNLOAD_FAILED`,
  `diag_fail_UPDATE_DOWNLOAD_SIZE_MISMATCH`.
- Tests: `apps/gate_gui/test/user_facing_errors_test.dart` rewrites
  `a failed download names the download, not the server response` and
  adds `a download of the wrong size asks for a fresh download`;
  `apps/gate_gui/test/audit_cleanup_test.dart` adds `RefusingDownload` and
  `a download the server refused names the download, not the code`.

Release evidence (2026-12-17): commit `93a597e` (fix), `508deca` (bump 1.0.51,
pubspec `1.0.51+51`); verify run `50069337829` success (21 Python guards ok);
build run `50070359687` success on all four jobs. GitHub release id `486512514`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.51) holds five assets.
Packages: `Gate-1.0.51-windows-x64.zip` 29,934,100 B sha256
`d98ecb003c849071818f5628ee5fc6f8d7fd3284baa8725023887d0118cb3828`,
`gate-1.0.51-android-arm64-v8a.apk` 20,878,016 B sha256
`746c240ff3f326713c1ff5ba1f1d009f61a29228c2370928721935af2cdf069f`,
`Gate-Setup-1.0.51-x64.exe` 21,313,150 B sha256
`1c7d32edf8e0039bdbf76279c2fd81afb63a98f65596cdcaa9cc2d0f0294a9f7`.
Deployed from `/tmp/gate-final-50070359687` with backup
`/srv/gate-backups/gate-1.0.51-before-50070359687`. Public read-back: zip/apk
sha matched the host, about 792 B no-store manifest, notes `/notes/1.0.51/`
3,386 B, pool 200 (526 servers, commit `3894adf3`, generated
2026-12-17T14:40:38Z), `/geo/cn.dat` 238,553 B, gate-dist.service active.
Older releases stayed valid: 1.0.50 (notes 3,386 B; zip 29,932,843 B; apk
20,874,548 B; setup 21,310,647 B), 1.0.49, 1.0.48, 1.0.47, 1.0.46, 1.0.45, 1.0.36
and 1.0.10 all answered HTTP 200, and every backup from 1.0.33 through 1.0.51
remains under `/srv/gate-backups/`.

## 1.0.52 - an Android install refusal keeps the verified package

- `apps/gate_gui/lib/state/app_controller.dart`: after a failed
  `installDownloadedUpdate`, a non-Linux platform threw the verified package
  away and returned to `available`, even when the installer refused before it
  touched the file (permission not granted, installer busy, session failed,
  cancelled). It now captures the `EngineException.code` of
  `installUpdatePackage` and keeps `updatePhase = ready` with the downloaded
  path for `_installKeepsVerifiedPackage`: `UPDATE_INSTALL_PERMISSION_UNAVAILABLE`,
  `UPDATE_INSTALL_PERMISSION_DENIED`, `UPDATE_INSTALL_IN_PROGRESS`,
  `UPDATE_INSTALL_SESSION_FAILED`, `UPDATE_INSTALL_CANCELLED`. A package the
  installer found invalid (`UPDATE_PACKAGE_INVALID`) and the desktop helper
  failures still discard and return to `available`.
- Tests: `apps/gate_gui/test/audit_cleanup_test.dart` adds `androidPackage`,
  `androidAvailable`, `an install waiting for Android permission keeps the
  verified package`, and `an Android package the installer rejects asks for a
  fresh download`.

Release evidence (2026-12-17): commit `835cc5c` (fix), `e9898a8` (bump 1.0.52,
pubspec `1.0.52+52`); verify run `50084844237` success (new tests ran, analyze
`No issues found! (ran in 7.2s)`); build run `50086142028` success on all four
jobs. GitHub release id `486627601`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.52) holds five assets.
Packages: `Gate-1.0.52-windows-x64.zip` 29,934,844 B sha256
`171a3f4ad26f6a986978fc786dfa902c5c6ba7d9a93884d104568ea6506d6832`,
`gate-1.0.52-android-arm64-v8a.apk` 20,878,164 B sha256
`3bf47a3c75d863be2d9fbb3504447f6849e56ec9a3a1a6cb28059e6a42fdda3e`,
`Gate-Setup-1.0.52-x64.exe` 21,313,153 B sha256
`5c28342136c7657cac6b992ef58beb2aa0f8a0e3ef7bc5516b40cf88541269b5`.
Deployed from `/tmp/gate-final-50086142028` with backup
`/srv/gate-backups/gate-1.0.52-before-50086142028`. Public read-back: zip/apk
sha matched the host, about 792 B no-store manifest, notes `/notes/1.0.52/`
3,386 B, pool 200 (512 servers, commit `61beeebc`, generated
2026-12-17T15:50:44Z), `/geo/cn.dat` 238,553 B, gate-dist.service active.
Older releases stayed valid: 1.0.51 (notes 3,386 B; zip 29,934,100 B; apk
20,878,016 B; setup 21,313,150 B), 1.0.50, 1.0.49, 1.0.46, 1.0.45, 1.0.36 and
1.0.10 all answered HTTP 200, and every backup from 1.0.33 through 1.0.52
remains under `/srv/gate-backups/`.

## 1.0.53 - a refused scene switch names the scene, not Operation failed

- `apps/gate_gui/lib/core/scenario_errors.dart` (new): `scenarioErrorKey(code)`
  moved out of `widgets/profiles_status.dart` so every surface shares one
  table, plus `SCENARIO_ACTIVATION_UNCONFIRMED => scenario_confirm_before_connect`.
- `apps/gate_gui/lib/core/user_facing_errors.dart`: `userFacingFailure` now
  sends any `SCENARIO_*` (and `SCENARIOS_UNSUPPORTED`) through
  `scenarioErrorKey` before the `diag_fail_` lookup. Scenes' refusal codes
  already had 23 localized keys, but from Connect the banner only said
  `operation_failed`.
- `apps/gate_gui/lib/state/app_controller.dart`: `_startConnection` throws
  `SCENARIO_ACTIVATION_UNCONFIRMED` with the existing
  `scenario_confirm_before_connect` text when `synchronizeActivation()` is
  still unconfirmed, instead of a code with no copy.
- `apps/gate_gui/lib/widgets/profiles_status.dart` and
  `apps/gate_gui/lib/screens/scenario_editor_screen.dart` call the shared
  helper. Tests: `apps/gate_gui/test/user_facing_errors_test.dart` adds the
  scenario-code coverage; the workflow's analyze job now includes lib.

Release evidence (2026-12-18): commit `f2336f1` (fix), `d0f873e` (bump 1.0.53,
pubspec `1.0.53+53`); verify run `50120655578` success; build run
`50124009142` success on all four jobs. GitHub release id `486865049`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.53) holds five assets.
Packages: `Gate-1.0.53-windows-x64.zip` 29,936,458 B sha256
`7c8683894be03767d704471ee5c6934e23976249f6f0f42cef479ec29ca047fe`,
`gate-1.0.53-android-arm64-v8a.apk` 20,878,536 B sha256
`f79af1cd1f7d818e4e2acb284983a21e15be81c468b591d5923bd57b95d4a853`,
`Gate-Setup-1.0.53-x64.exe` 21,314,463 B sha256
`7d2e5f7162bfbce7227be85cd77c6daabf83aad76abc91f226228a619d094567`.
Deployed from `/tmp/gate-final-50124009142` with backup
`/srv/gate-backups/gate-1.0.53-before-50124009142`. Public read-back: zip/apk
sha matched the host, about 792 B no-store manifest, notes `/notes/1.0.53/`
3,386 B, pool 200 (520 servers, commit `26d85c9a`, generated
2026-12-17T19:00:42Z), `/geo/cn.dat` 238,553 B, gate-dist.service active.
Older releases stayed valid: 1.0.52 (notes 3,386 B; zip 29,934,844 B; apk
20,878,164 B; setup 21,313,153 B), 1.0.51, 1.0.50, 1.0.49, 1.0.48, 1.0.47,
1.0.46, 1.0.45, 1.0.36 and 1.0.10 all answered HTTP 200, and every backup
from 1.0.33 through 1.0.53 remains under `/srv/gate-backups/`.

## 1.0.54 - engine control failures name the part, not Operation failed

- `apps/gate_gui/lib/core/l10n/*.dart` (21 locales) gain six
  `diag_fail_*` keys: `DATA_PLANE_FAILED`, `PROXY_LISTENER_FAILED`,
  `PLATFORM_VPN_FAILED`, `GEO_RULES_FAILED`, `PERSISTENCE_FAILED`,
  `VPN_GATE_FAILED`. All six are emitted by `crates/gate-engine/src/lib.rs`
  `control_error_code` and reach the connection banner through
  `userFacingFailure`, where they previously had no copy and fell back to
  the generic `operation_failed`.
- `apps/gate_gui/lib/core/user_facing_errors.dart`: remediation routing now
  sends `PERSISTENCE_FAILED` to `diag_fix_check_app_data`,
  `PLATFORM_VPN_FAILED` to `diag_fix_restore_platform_state`, and leaves
  the other four on the default (retry plus export diagnostics).
- `apps/gate_gui/test/user_facing_errors_test.dart`: new case
  `engine control failures say which part stopped, not "try again"` walks
  every catalog and checks title plus remediation for the six codes.

Release evidence (2026-12-18): commit `f2a0855` (fix), `a601896` (bump
1.0.54, pubspec `1.0.54+54`); verify run `50139099970` success; build run
`50140552402` success on all four jobs. GitHub release id `486959300`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.54) holds five
assets. Packages: `Gate-1.0.54-windows-x64.zip` 29,940,681 B sha256
`85c8907fc0ceb8ad69f6bc78289c2400abd386f48427d7fec50d349c43447e99`,
`gate-1.0.54-android-arm64-v8a.apk` 20,882,744 B sha256
`a03e5e47e96c381be8b5c14ec6950ae660cb02f7402489645221d0f558683c89`,
`Gate-Setup-1.0.54-x64.exe` 21,316,146 B sha256
`865dadf2b835a38e06289b30fe408af71f1670c97f8f9dd886a6cfa4f4b2607d`.
Deployed from `/tmp/gate-final-50140552402` with backup
`/srv/gate-backups/gate-1.0.54-before-50140552402`. Public read-back: zip and
apk HTTP 200 with sha matched the host, 792 B no-store manifest, notes
`/notes/1.0.54/` 3,386 B, pool 200 (567 servers, commit `112d0dce`,
generated 2026-12-17T20:10:24Z), `/geo/cn.dat` 238,553 B, gate-dist.service
active. Older releases stayed valid: 1.0.53 (notes 3,386 B; zip 29,936,458 B;
apk 20,878,536 B; setup 21,314,463 B), 1.0.52, 1.0.51, 1.0.50, 1.0.45,
1.0.36 and 1.0.10 all answered HTTP 200, and every backup from 1.0.33
through 1.0.54 remains under `/srv/gate-backups/`.

## 1.0.55 - a failed manual update check clears the notice it replaced

- `apps/gate_gui/lib/state/app_controller.dart`: `_checkForUpdates` now clears
  `lastNotice` when a manual check starts (`if (!silent) lastNotice = null`).
  Previously the notice from an earlier action ("You are up to date" / "Update
  available") stayed on screen above a manual check that just failed, so the
  Settings card carried both the failure and a stale success line. Silent
  startup checks leave the notice alone.
- `apps/gate_gui/test/audit_cleanup_test.dart`: new case `a failed manual
  check clears the notice the last check left` — a successful manual check
  sets `already_latest`, a following failed manual check leaves `lastNotice`
  null, the network error in the update card, and the phase at idle.

Release evidence (2026-12-18): commit `265435a` (fix), `cd4bf15` (bump
1.0.55, pubspec `1.0.55+55`); verify run `50153220363` success; build run
`50154366809` success on all four jobs. GitHub release id `487046023`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.55) holds five
assets. Packages: `Gate-1.0.55-windows-x64.zip` 29,940,326 B sha256
`f8cc4037c598d2dfcfaef7f15db25e1dbf42245990673d46b587e3a6b3467064`,
`gate-1.0.55-android-arm64-v8a.apk` 20,882,780 B sha256
`3677111d01d71ea9e46c9cd3c9c6fc762e0471a06bed83fcd869cf65ced5823f`,
`Gate-Setup-1.0.55-x64.exe` 21,315,943 B sha256
`0cb4a62f240cb6382f2d12cc9e812672e260f18f732439223fb6b7145ceba5fa`.
Deployed from `/tmp/gate-final-50154366809` with backup
`/srv/gate-backups/gate-1.0.55-before-50154366809`. Public read-back: zip and
apk HTTP 200 with sha matched the host, 792 B no-store manifest, notes
`/notes/1.0.55/` 3,386 B, pool 200 (531 servers, commit `c586dcac`,
generated 2026-12-17T21:30:57Z), `/geo/cn.dat` 238,553 B, gate-dist.service
active. Older releases stayed valid: 1.0.54 (notes 3,386 B; zip 29,940,681 B;
apk 20,882,744 B; setup 21,316,146 B), 1.0.53, 1.0.52, 1.0.51, 1.0.50,
1.0.45, 1.0.36 and 1.0.10 all answered HTTP 200, and every backup from
1.0.33 through 1.0.55 remains under `/srv/gate-backups/`.

## 1.0.56 - a failed recents switch is stated once on Settings

- `apps/gate_gui/lib/screens/settings_screen.dart`: the top error banner no
  longer repeats a failed "hide from recent apps" switch. The Android tile
  already shows the same failure in its subtitle with the Retry button right
  below it, so the banner called one failure two separate problems. The banner
  still shows every other `lastError`, and the tile keeps its own message and
  Retry.
- `apps/gate_gui/test/recents_visibility_test.dart`: `failed write reads back
  native state and exposes a retry` now also expects the failure text to be on
  screen exactly once.
- `.github/workflows/gate-build.yml`: the recents visibility regression file is
  now part of the Flutter regression test list (its 12 cases run in CI, 210
  tests total, up from 198), so the assertion above is enforced on every push.

Release evidence (2026-12-18): commit `46e5ca6` (fix), `ce6bf9e` (CI test
list), `4ecf78b` (bump 1.0.56, pubspec `1.0.56+56`); verify run `50177536042`
success before the CI change and `50180697999` success after it (210 tests,
`recents_visibility_test.dart` included, analyze clean); build run
`50184050991` success on all four jobs. GitHub release id `487200758`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.56) holds five assets.
Packages: `Gate-1.0.56-windows-x64.zip` 29,939,912 B sha256
`cf805878bc3e5e90c7bd29f863a6698d60c8557c6dd80c08b8a7846d650d4d3e`,
`gate-1.0.56-android-arm64-v8a.apk` 20,883,280 B sha256
`4a859ce0aefb2f9d25f7dc739ce0ecac59989f0431f7f4f14733af8dc37eaa1a`,
`Gate-Setup-1.0.56-x64.exe` 21,312,596 B sha256
`ae99f64d68cf6375582aebb72a4de930e54916eaf1c5070defed323ff3afd09d`,
`latest.json` 792 B sha256
`9dad8141c6843a079dd4352860fd67ade0b5ae607a0a23c1eeee603e28961cb8`,
`notes-1.0.56.html` 3,386 B sha256
`723abc1e5c6cf6f95d5441fa03c20a9d3a1c3281281dca2856a167f34b2c9801`.
Deployed from `/tmp/gate-final-50184050991` with backup
`/srv/gate-backups/gate-1.0.56-before-50184050991`. Public read-back: zip and
apk HTTP 200 with sha matched the host, 792 B no-store manifest, notes
`/notes/1.0.56/` 3,386 B, pool 200 (512 servers, commit `53cb39b0`,
generated 2026-12-18T00:10:14Z), `/geo/cn.dat` 238,553 B, gate-dist.service
active. Older releases stayed valid: 1.0.55 (notes 3,386 B; zip 29,940,326 B;
apk 20,882,780 B; setup 21,315,943 B), 1.0.54, 1.0.53, 1.0.52, 1.0.51, 1.0.50,
1.0.45, 1.0.36 and 1.0.10 all answered HTTP 200, and every backup from 1.0.33
through 1.0.56 remains under `/srv/gate-backups/`.

## 1.0.57 - a refused Geo save is stated once beside the save button

- `apps/gate_gui/lib/screens/geo_direct_settings_screen.dart`: when
  `saveNetwork` refuses a routing save (an engine capability gate such as an
  endpoint the installed engine does not support) it writes the reason to
  `controller.lastError`, and the screen copied that same sentence into the
  `SaveChangesBar` while the page-top banner showed it too. The screen now
  keeps the reason in one place: when the action bar already displays the
  `lastError` text (no validation or status message taking precedence), the
  top banner stays hidden; every other banner case is unchanged. Import order
  fixed for `directives_ordering`.
- `apps/gate_gui/test/bypass_settings_test.dart`: new case `a refused Geo save
  states its reason once beside the save button` (engine without automatic
  endpoints, US GeoIP-only bypass rule, save via the bar) asserts
  `lastError == endpoint_unsupported` and that the sentence is on screen
  exactly once.
- `.github/workflows/gate-build.yml`: `test/bypass_settings_test.dart` added to
  the Flutter regression test list and
  `lib/screens/geo_direct_settings_screen.dart` added to `flutter analyze`
  (22 items).

Release evidence (2026-12-18): commit `3834cd7` (fix), `6ac573c` (import
order), `76be932` (bump 1.0.57, pubspec `1.0.57+57`); verify run `50204081926`
ran 225 tests green but failed analysis on import order, and `50204786205`
was green (225 tests, analyze clean); build run `50205980519` success on all
four jobs. GitHub release id `487304070`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.57) holds five assets.
Packages: `Gate-1.0.57-windows-x64.zip` 29,941,510 B sha256
`de94086ea25032bc8bb994168e3e0e8ceba345b2510f4467660e43f05a2bb469`,
`gate-1.0.57-android-arm64-v8a.apk` 20,883,220 B sha256
`28400a8ae38ea4885ae1d16b2d8643f6b40d7cd7ea1fb9a1c2abd524dcf26e21`,
`Gate-Setup-1.0.57-x64.exe` 21,316,522 B sha256
`e25a4b4588b51a6174cc27f749a67f92330ef402f3269e2ba779e2e492574d4a`,
`latest.json` 792 B sha256
`19a20b5b700e0de74ebee5b73e0e81c0bb82ac78ffab854ed9b499d661bb04f3`,
`notes-1.0.57.html` 3,386 B sha256
`5c864ffea7ca72f6250b2f6ebfa88630fc6f6dba6012c127a5608c0898082901`.
Deployed from `/tmp/gate-final-50205980519` with backup
`/srv/gate-backups/gate-1.0.57-before-50205980519`. Public read-back: zip and
apk HTTP 200 with sha matched the host, 792 B no-store manifest, notes
`/notes/1.0.57/` 3,386 B, pool 200 (539 servers, commit `5059ff71`,
generated 2026-12-18T02:30:32Z), `/geo/cn.dat` 238,553 B, gate-dist.service
active. Older releases stayed valid: 1.0.56 (notes 3,386 B; zip 29,939,912 B;
apk 20,883,280 B; setup 21,312,596 B), 1.0.55, 1.0.54, 1.0.53, 1.0.52, 1.0.51,
1.0.50, 1.0.45, 1.0.36 and 1.0.10 all answered HTTP 200, and every backup from
1.0.33 through 1.0.57 (25 in total) remains under `/srv/gate-backups/`.

## 1.0.58 - a diagnostic run that skipped most checks stops calling itself clean

- `apps/gate_gui/lib/widgets/diagnostics/diagnostic_results.dart`: the
  completed-run conclusion only asked whether there were failed or warning
  findings, so a run whose checks were largely skipped printed the green
  "No problems found" line even though the diagnostics verdict already calls
  such a run inconclusive (`only_skips_remain`: three or more skipped checks,
  nothing failed or warned). The conclusion now counts skipped findings; when
  nothing failed or warned but at least three checks were skipped, it shows a
  neutral line that names the skipped count instead of the green success
  line.
- `apps/gate_gui/lib/core/l10n/ux_refinements.dart`: new
  `diag_conclusion_skipped` key in all 21 UI locales ("No failures, but
  {count} checks were skipped" and equivalents), kept beside
  `diag_conclusion_clear` in every refinement map.
- `apps/gate_gui/test/diagnostic_conclusion_test.dart`: new widget regression
  with two cases: two passed and three skipped checks produce the neutral
  skipped line and no "No problems found"; a clean run with only two skipped
  checks still reads as clear. `ux_refinements_strings_test.dart` covers the
  new key and its `{count}` placeholder.
- `.github/workflows/gate-build.yml`: `test/diagnostic_conclusion_test.dart`
  added to the Flutter regression test list and
  `lib/widgets/diagnostics/diagnostic_results.dart` added to `flutter analyze`
  (23 items).

Release evidence (2026-12-18): commit `dcd664e` (fix), `a184cbc` (bump
1.0.58, pubspec `1.0.58+58`); verify run `50216945959` green (227 tests,
analyze clean, both new diagnostic conclusion cases listed as passing); build
run `50217694288` success on all four jobs. GitHub release id `487369326`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.58) holds five assets.
Packages: `Gate-1.0.58-windows-x64.zip` 29,941,188 B sha256
`42b2d5276b178a63d3d09e07342861f27a9f85ff941ba7ec47c504da304773f2`,
`gate-1.0.58-android-arm64-v8a.apk` 20,884,700 B sha256
`afbfc647b2b8d8d98d3457460f1050a68f84d97e48374396f32c2b337c9aea4c`,
`Gate-Setup-1.0.58-x64.exe` 21,313,485 B sha256
`9bf344090f0b916bdbabe632d808ff86fd617b2584391d2f2607b56115e4ff73`,
`latest.json` 792 B sha256
`fe3b44f20192b29a2abb3ae0b698be6995b20c2268b54be27cf666ad79e7a89e`,
`notes-1.0.58.html` 3,386 B sha256
`472eef4b0d5c2e098b4f9598c4cd62b040bef342fb0f50f551452b0cc5dbe400`.
Deployed from `/tmp/gate-final-50217694288` with backup
`/srv/gate-backups/gate-1.0.58-before-50217694288`. Public read-back: zip and
apk HTTP 200 with sha matched the host, 792 B no-store manifest, notes
`/notes/1.0.58/` 3,386 B, pool 200 (596 servers, commit `382bcc1e`,
generated 2026-12-18T04:00:42Z), `/geo/cn.dat` 238,553 B, gate-dist.service
active. Older releases stayed valid: 1.0.57 (notes 3,386 B; zip 29,941,510 B;
apk 20,883,220 B; setup 21,316,522 B), 1.0.56, 1.0.55, 1.0.54, 1.0.53, 1.0.52,
1.0.51, 1.0.50, 1.0.45, 1.0.36 and 1.0.10 all answered HTTP 200, and every
backup from 1.0.33 through 1.0.58 (26 in total) remains under
`/srv/gate-backups/`.

## 1.0.59 - a refused diagnostic action names what happened instead of Operation failed

- `apps/gate_gui/lib/core/user_facing_errors.dart`: the diagnostics control
  errors `DIAGNOSTICS_EXPORT_FAILED`, `DIAGNOSTICS_NOT_STARTED` and
  `DIAGNOSTIC_SESSION_MISMATCH` had no title or repair text, so a failed
  export, a cancel with no run in progress, or an export racing a restart fell
  back to the generic "Operation failed". They now resolve to dedicated
  `diag_fail_*` titles; export guidance points to a new
  `diag_fix_export_bundle` line in all 21 UI locales, while "not started" and
  "session mismatch" map to `diag_fix_none` because there is nothing to
  repair.
- `apps/gate_gui/lib/core/l10n/<locale>.dart` (21 files): new
  `diag_fail_DIAGNOSTICS_EXPORT_FAILED`, `diag_fail_DIAGNOSTICS_NOT_STARTED`,
  `diag_fail_DIAGNOSTIC_SESSION_MISMATCH` and `diag_fix_export_bundle` keys
  (e.g. "Gate could not save the diagnostic bundle", "No diagnostic run is
  in progress", "That diagnostic run is no longer current", "Choose a folder
  Gate can write to, then export the diagnostic bundle again.").
- `apps/gate_gui/test/user_facing_errors_test.dart`: new case "a refused
  diagnostic export names the folder it needs" checks all three codes across
  every locale catalog; the Turkish catalog's apostrophe in `Gate\'in` was
  escaped after the first verify run failed to compile `lib/core/l10n/tr.dart`.

Release evidence (2026-12-18): commits `65dabce` (fix), `13899a6` (Turkish
apostrophe), `e1ff0e2` (bump 1.0.59, pubspec `1.0.59+59`); verify run
`50227420966` green (228 tests, analyze clean, new case listed as passing);
build run `50228117892` success on all four jobs. GitHub release id `487428962`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.59) holds five assets.
Packages: `Gate-1.0.59-windows-x64.zip` 29,945,352 B sha256
`bf5934021a40808a31a286c763e38fb73cdd6374c6409c6aeb3c8f36826a096d`,
`gate-1.0.59-android-arm64-v8a.apk` 20,886,456 B sha256
`6bc4678f566a91bd6ec24fc373b746b283e13f275c6fa600f212a49a24c34a47`,
`Gate-Setup-1.0.59-x64.exe` 21,319,949 B sha256
`58fc1d85b74dbc6f1626c477c784cab3c4e3d2017b3dc3e9e03bad1a60c7d712`,
`latest.json` 792 B sha256
`ea6ebf2598cbd0c7723b88df8f069171f79a9bada8cd9b6d03d2b2ff70ee4123`,
`notes-1.0.59.html` 3,386 B sha256
`47ea81061edc948c9526ea7c275a49b150e464cd25432583ed2102a02e8d5308`.
Deployed from `/tmp/gate-final-50228117892` with backup
`/srv/gate-backups/gate-1.0.59-before-50228117892`. Public read-back: zip and
apk HTTP 200 with sha matched the host, 792 B no-store manifest, notes
`/notes/1.0.59/` 3,386 B, pool 200 (591 servers, commit `a55e5829`,
generated 2026-12-18T05:30:55Z), `/geo/cn.dat` 238,553 B, gate-dist.service
active. Older releases stayed valid: 1.0.58 (notes 3,386 B; zip 29,941,188 B;
apk 20,884,700 B; setup 21,313,485 B), 1.0.57 (3,386 B; 29,941,510 B;
20,883,220 B; 21,316,522 B), and 1.0.56, 1.0.55, 1.0.54, 1.0.53, 1.0.52,
1.0.51, 1.0.50, 1.0.45, 1.0.36 and 1.0.10 all answered HTTP 200, and every
backup from 1.0.33 through 1.0.59 (27 in total) remains under
`/srv/gate-backups/`.

## 1.0.60 - a refused secret copy or export names the clipboard and the folder

- `apps/gate_gui/lib/core/user_facing_errors.dart`: the engine reports both a
  clipboard copy of the WARP license key that the system refused and a
  config.json export whose destination could not be written as
  `SENSITIVE_OUTPUT_FAILED`. With no `diag_fail_*` entry that code fell back
  to "Operation failed". It now resolves to a dedicated title and the new
  `diag_fix_copy_or_save_secret` advice in all 21 UI locales.
- `apps/gate_gui/lib/core/l10n/<locale>.dart` (21 files): new
  `diag_fail_SENSITIVE_OUTPUT_FAILED` ("Gate could not copy the license key
  or save config.json" and equivalents) and `diag_fix_copy_or_save_secret`
  ("Close apps that are using the clipboard, or choose a folder Gate can
  write to, then try again.") keys.
- `apps/gate_gui/test/user_facing_errors_test.dart`: new case "a secret that
  could not leave Gate names its exit" checks the code across every locale
  catalog.

Release evidence (2026-12-18): commit `003a6b5` (fix), `ba9c6fe` (bump
1.0.60, pubspec `1.0.60+60`); verify run `50236883613` green (229 tests,
analyze clean, 23 items); build run `50237586884` success on all four jobs.
GitHub release id `487481750`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.60) holds five assets.
Packages: `Gate-1.0.60-windows-x64.zip` 29,948,037 B sha256
`f8c351af6d29160e20d35196604c1a8a24ccabab82a35a842067a1b32770f30c`,
`gate-1.0.60-android-arm64-v8a.apk` 20,888,116 B sha256
`2252a4c591da2b50f9df03c187cfa1d8a04d2adee2efb363108cdba944e48ba0`,
`Gate-Setup-1.0.60-x64.exe` 21,322,757 B sha256
`a9c041dac026863c2201a032181687711a3acd80719d821b9f933b7f12c4b0a1`,
`latest.json` 792 B sha256
`9beeff8f41890deb567580a14552e5957af5cae182ea99c456ed090e02e994f3`,
`notes-1.0.60.html` 3,386 B sha256
`5c3244d4b5662d8039692d5bbbd15926c753b6bfe93d4ab37a049161e3e0f15f`.
Deployed from `/tmp/gate-final-50237586884` with backup
`/srv/gate-backups/gate-1.0.60-before-50237586884`. Public read-back: zip and
apk HTTP 200 with sha matched the host, 792 B no-store manifest, notes
`/notes/1.0.60/` 3,386 B, pool 200 (555 servers, commit `f8572bbe`,
generated 2026-12-18T06:40:29Z), `/geo/cn.dat` 238,553 B, gate-dist.service
active. Older releases stayed valid: 1.0.59 (notes 3,386 B; zip 29,945,352 B;
apk 20,886,456 B; setup 21,319,949 B), and 1.0.58, 1.0.57, 1.0.56, 1.0.55,
1.0.54, 1.0.53, 1.0.52, 1.0.51, 1.0.50, 1.0.45, 1.0.36 and 1.0.10 all
answered HTTP 200, and every backup from 1.0.33 through 1.0.60 (28 in total)
remains under `/srv/gate-backups/`.

## 1.0.91 - update install and exit cleanup races are closed

- `clearAllData()` now refuses while a native installer is pending and shows
  the reason in the clear-data panel. `installDownloadedUpdate()` refuses
  while exit cleanup or data clearing is running. `downloadUpdate()` refuses
  after exit cleanup starts, and `_disconnectForExit()` cancels an in-flight
  update download, bumps the operation generation, and resets
  `downloading`/`verifying` to `idle` while preserving a `ready` package.
  Regression coverage: `apps/gate_gui/test/audit_cleanup_test.dart`,
  `apps/gate_gui/test/clear_data_panel_test.dart`,
  `tool/tests/test_gate_clear_install_feedback.py`, and
  `tool/tests/test_gate_update_exit_race.py`. Code fixes are in
  `da678c0`; the verified CI receipt is in `986b865`.
- All 21 locale catalogues gained the `SYSTEM_PROXY_APPLY_FAILED` copy with a
  generic fallback. The version commit is `412eb6b`, bumped to 1.0.91.
- Release: full build run
  [51368937238](https://github.com/skykov/gate/actions/runs/51368937238) on
  `main` @ `412eb6b` passed (Regression checks, Windows x64, Android
  arm64-v8a, Collect artefacts; Render README artwork skipped). Artifacts:
  zip 30,038,333 B
  `a55864383f392aef207c749f8e53c772738df336e2943279aa08a17f7d694448`,
  setup 21,366,211 B
  `ae17a86963c396a6b10ad68b56e55206be693a5ad0a1c659af2a8f92c9a8f128`,
  apk 20,984,808 B
  `2c7cf18d0380fe71e8d14c94880dee81bf290a2f26c25fb54fc86c81b3d86dda`,
  latest.json 792 B
  `7237c4f269111f84732f4506dcde127e440240fbf46df76937bc15e503e0c805`,
  notes 3,386 B
  `d4817ac52456a449c567cf26a2a5360748c571293324eb002bb731cd3d4d1b35`.
  GitHub release 494859565 (`v1.0.91`) in `skykov/gate-dist`. Deployed from
  `/tmp/gate-final-51368937238` with backup
  `/srv/gate-backups/gate-1.0.91-before-51368937238`. Public read-back
  (`_release/gate-1.0.91/public-verification.txt`, 144 lines): manifest
  1.0.91 with 2 artifacts, zip and apk HTTP 200 with server-side sha matched
  the host, notes `/notes/1.0.91/` 3,386 B, old releases 1.0.46–1.0.90 and
  anchors 1.0.45/1.0.36/1.0.10 answered, pool/geo/systemd checks passed.
- Run 51374969805 (branch `build/1.0.91-20261223`, same commit) finished
  later with Android and Collect artefacts skipped; it produced no release
  assets and is not a release source. Two partial veth workarounds for the
  probe namespace issue were replaced on 2026-12-23 by persistent
  `ExecStartPre` recreation in `tool/gate_pool/gate-pool-probe.service`
  (deployed; source commit pending at the time of writing).

## 1.0.90 - the diagnostic bundle path copies in one tap

- The diagnostics export panel showed the bundle path in a read-only
  selectable field, so Windows users had to drag-select the whole path before
  they could paste it anywhere. The panel now has a `Copy path` action next to
  the exported path and confirms with `Path copied`, with the two new strings
  (`copy_path`, `path_copied`) translated in all 21 catalogues through
  `ux_refinements.dart`. A widget test (`diagnostics_copy_path_test.dart`)
  covers the tap and the confirmation, and `tool/tests/test_gate_diagnostic_copy_path.py`
  guards the panel, the strings and the workflow wiring. Commit `be45107`;
  commit `c5412cf` sorts the panel's imports so the analyzer stays clean.
- Release: full build 50989189938 passed. Artifacts: zip 30,035,808 B
  `d158bb08dd75a22e5b13597298fe64eed9aa0ac614328aefc2019ad978310f95`,
  apk 20,983,972 B
  `a896de6b38cc194812068a4fc33d3f3814fae8a74ac8e22641fb77578eaf01bf`,
  setup 21,365,636 B
  `7cf41cb03c938ef794ca59094ec2b7b8e9711cef0599d25d7d841d95cd09c182`,
  latest.json 792 B
  `d274baec98d189e54547f3d98f846350c799efaa51da2274da0e1a920dd1e152`,
  notes 3,386 B
  `87f2d51bde8a29bf75b19a94891fa3a81e72d91bfa38ffbffe85feb988ff7661`.
  GitHub release 492397888 (v1.0.90) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50989189938` with backup
  `/srv/gate-backups/gate-1.0.90-before-50989189938`. Public read-back
  (`_release/gate-1.0.90/public-verification.txt`, 143 lines): manifest
  1.0.90 with 2 artifacts, zip and apk HTTP 200 with server-side sha matched
  the host, notes `/notes/1.0.90/` 3,386 B, pool 200 (635 servers,
  commit `b26eeb6757a50dec0201a81ce8a4dfb8e79023ad`, generated 2026-12-22T07:31:08.924Z), cn.dat 238,553 B,
  gate-dist.service active and host files matched the declared sha.
- Commit `4ad7fcb` bumps the version to 1.0.90.

## 1.0.89 - the tool contracts run in CI and the German and Turkish copy gets its letters back

- The verifier now runs the reliability catalogues and five repository
  contracts on every build: `Reliability catalogues` runs
  `tool/test_reliability_catalogs.py` and `Repository contracts` runs
  `test_release_contract.py`, `test_diagnostics_contract.py`,
  `test_check_repository_policy.py`, `test_android_symbol_reuse.py` and
  `test_archive_flutter_symbols.py`. The catalogue assertion said the Chinese
  `diag_fail_*` titles equalled the 69 Rust transport failure codes, but the
  Chinese table also titles client-side operation failures (backup, update,
  engine controls), so it now asserts the Rust set is a subset (69 codes
  against 124 Chinese titles). Commit `a30b498`.
- German and Turkish copy had drifted back to ASCII transliterations: 26
  German strings such as `Waehle`, `Bestaetigung` and `zurueck` became
  `Wähle`, `Bestätigung` and `zurück`, and three Turkish strings got their
  dotted/dotless letters and `ı`/`İ` back (44 replacements over 25 lines in
  `de.dart`, three lines in `tr.dart`). `tool/tests/test_gate_l10n_orthography.py`
  guards every word on the list and the workflow runs it as `L10n orthography`.
  Commit `589f3e2`.
- Release: full build 50974479360 passed. Artifacts: zip 30,034,127 B
  `01a01d690c1849dd671dabd6e3e66679173a9278ea350137bfea84ee0bcba597`,
  apk 20,983,384 B
  `e8351f15fa00b93b6cee2435aa19031dd59513ce219aaf4eb3493f62014dcbc6`,
  setup 21,364,577 B
  `42e9af2524f97cf37346f7eb97553be7368a219b3b37cf18286747fdf3b2ea91`,
  latest.json 792 B
  `0362dcc36226372e0669e9885f7446738e544bf8c34e05e0b7150dfedde0cf71`,
  notes 3,386 B
  `1b21fde00bd40db072f9f73cf0b09290ab647f6944c85f5008d418739492b207`.
  GitHub release 492307177 (v1.0.89) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50974479360` with backup
  `/srv/gate-backups/gate-1.0.89-before-50974479360`. Public read-back
  (`_release/gate-1.0.89/public-verification.txt`, 140 lines): manifest
  1.0.89 with 2 artifacts, zip and apk HTTP 200 with server-side sha matched
  the host, notes `/notes/1.0.89/` 3,386 B, pool 200 (603 servers,
  commit `20e5bcc5a0e467918d075eac6eac0e5a806b3de3`, generated 2026-12-22T06:20:33.281Z), cn.dat 238,553 B,
  gate-dist.service active and host files matched the declared sha.

## 1.0.88 - the update card drops its check result when the update moves on

- The inline result of a manual update check could outlive the check it
  described: `AppController.updateCheckSummary` survived starting a download,
  installing an update, the install finishing, dismissing the notice and a
  result that arrived too late. It is now cleared in `downloadUpdate`,
  `installDownloadedUpdate`, `noteUpdateInstallFinished` and `clearNotice`, and
  `settings_screen.dart` hides the inline row while `updateOperationActive` is
  set or an `updateError` is showing, so the card never claims "already up to
  date" while a download or an error is on screen. `settings_update_result_test.dart`
  adds `dismissing the notice also drops the inline check result` and
  `tool/tests/test_gate_update_result.py` guards the new clears. Commit
  `35f061e`.
- Every README now states where Gate connects and when: a `### Network
  destinations` section ahead of the limits lists `dl.903333.xyz`, the `ip.sb`
  exit-IP probe, `vpngate.net`, `raw.githubusercontent.com`,
  `cdn.jsdelivr.net`, subscription and custom endpoints, and the current
  network's DNS servers, plus how account and chain secrets are stored and
  which files hold plain-text credentials. `tool/tests/test_gate_privacy_disclosures.py`
  guards all eight READMEs and the workflow runs it. Commit `cb531ba`.
- Release: full build 50952972892 passed. Artifacts: zip 30,035,509 B
  `4d34336b8d38b44ba69908d9207f980a1224aca0312619796050606861924c3b`,
  apk 20,983,528 B
  `0b55276db411ddff0076fc55fe7a071f11eda5be33ab07258d923dd085ba8879`,
  setup 21,367,277 B
  `7576618a938837c34fb5b79d712770fc997f0e6b822db7d550977328ccbdcc14`,
  latest.json 792 B
  `81b1fd54548aa9842388dd7a21d159fb039b5232597be201bc622affde6ed45e`,
  notes 3,386 B
  `71dd242edb3431a31748d8caa5937fd8f6078bbc2aa8a1647578c850e2b5a467`.
  GitHub release 492246458 (v1.0.88) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50952972892` with backup
  `/srv/gate-backups/gate-1.0.88-before-50952972892`. Public read-back
  (`_release/gate-1.0.88/public-verification.txt`, 137 lines): manifest
  1.0.88 with 2 artifacts, zip and apk HTTP 200 with server-side sha matched
  the host, notes `/notes/1.0.88/` 3,386 B, pool 200 (654 servers,
  commit `37d0bfc789eff0e881b07490cec1d7c28df063b4`, generated 2026-12-22T04:30:40.190Z), cn.dat 238,553 B,
  gate-dist.service active and host files matched the declared sha.

## 1.0.87 - saving network settings stays with the account that asked

- `AppController.saveNetwork` could write a settings change into whichever
  profile was active when the engine call returned: the capability refresh and
  the settings-state read both await, so switching accounts in between let the
  edit land on the new profile. `saveNetwork` now captures the data
  generation before the first await and re-checks the generation, the active
  account and quit admission after rule preparation, dropping the write when
  any of them moved. Commit `ac31d3d`.
- `apps/gate_gui/test/network_save_generation_test.dart` holds the engine
  capabilities behind a gate and switches accounts while the save is parked;
  `tool/tests/test_gate_network_save_guard.py` guards the re-checks and the
  workflow runs both. The held-capabilities engine now advertises the full
  capable set so the saving account keeps its TLS fingerprint. Commits
  `6960b0e` and `b05c840`. Commit `5f00eed` bumps the version to 1.0.87.
- Release: full build 50940080935 passed. Artifacts: zip 30,033,791 B
  `be0ed8bb9eac1e7eaaaac75463a91e764b3981b47afd10a559b08d6a8888c2e2`,
  apk 20,983,252 B
  `989c190372c883ceed41def984955f6759fb3dfb6b95823c7082b9de1c654499`,
  setup 21,367,956 B
  `1c8b67bcd5263975a6c1bb97f116ff68ad2c52c7b49abd4f66b5d5136e134d3c`,
  latest.json 792 B
  `3190190a5f6c3d01751b9cc1a3a39d725f3880b0a57efee1798243dcc45fc8ee`,
  notes 3,386 B
  `941c833f4d2da44cdf902c9db57d2f2a400e590b078e4df6643c9ef3c4bbfe9e`.
  GitHub release 492111126 (v1.0.87) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50940080935` with backup
  `/srv/gate-backups/gate-1.0.87-before-50940080935`. Public read-back
  (`_release/gate-1.0.87/public-verification.txt`, 135 lines): manifest
  1.0.87 with 2 artifacts, zip and apk HTTP 200 with server-side sha matched
  the host, notes `/notes/1.0.87/` 3,386 B, pool 200 (617 servers,
  commit `ef9756def4d867ef269d47ea8570446f28b595f8`, generated 2026-12-22T01:40:52.206Z), cn.dat 238,553 B,
  gate-dist.service active and host files matched the declared sha.

## 1.0.86 - the setup and uninstall windows follow the Gate green

- `packaging/windows/setup/tokens.json` carried the retired orange palette
  (primary `#C2500C`), so the native bootstrapper and uninstaller still
  painted orange while the Flutter app used the Gate green. The tokens now
  derive from the app palette, `packaging/windows/bootstrapper/setup_tokens.h`
  and `crates/gate-uninstall/src/tokens_generated.rs` were regenerated with
  `tool/generate_windows_setup_tokens.py`, and
  `tool/test_windows_setup_tokens.py` asserts the Gate colors, and
  `.github/workflows/gate-build.yml` runs it in the verify job. Commit `5aa043e`.
- Every README language drops the v0.4.0 download note and the stale
  self-signed signing wording (commit `131ea88`); the titlebar restore
  button in the 20 translations now says restoring the window instead of
  restoring the app (commit `0dc2f52`). Commit `e4f87b9` bumps the version
  to 1.0.86.
- Release: full build 50922932763 passed all four jobs (Render README
  artwork skipped as before). Artifacts: zip 30,034,979 B
  `3b84373ed58b9cc65a64c68b532411c2db1eb05130be0aa70f918ce7d6a6d90d`,
  apk 20,982,776 B
  `c9f9b80490db61bd930abd19c0b2139f77457581c00e1e0fbf5cb86ed79c83e0`,
  setup 21,366,051 B
  `049c3ed7471003fd234bd7049c91858db2739204b62929f5815f77397c6c8717`,
  latest.json 792 B
  `730452ec2ee2b41343f1c637326d35f6eebe208b65ea9be3db2e1aa81fb8d2b8`,
  notes 3,386 B
  `30b9f345741af4d596dfbc824ba61abbbf557c7246bd5ae8727e16a492766878`.
  GitHub release 492035029 (v1.0.86) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50922932763` with backup
  `/srv/gate-backups/gate-1.0.86-before-50922932763`. Public read-back
  (`_release/gate-1.0.86/public-verification.txt`, 131 lines): manifest
  1.0.86 with 2 artifacts, zip and apk HTTP 200 with server-side sha matched
  the host, notes `/notes/1.0.86/` 3,386 B, pool 200 (678 servers,
  commit `b949e23613c296264ef1cd4d0cfff80d9ec18f64`, generated 2026-12-22T00:10:33.792Z), cn.dat 238,553 B,
  gate-dist.service active and host files matched the declared sha.

## 1.0.85 - the chained VPN Gate handshake gets a bounded grace window

- `crates/gate-transport/src/vpngate.rs` replaces the bare
  `underlay_grace: Option<Instant>` with an `UnderlayGrace` deadline that is
  opened once by the first non-connected underlay report after a session is
  established and never pushed out by later reports. While the window is
  open the driver keeps publishing CONNECTED with packet admission withheld
  instead of tearing the tunnel down, and `event(..., underlay_held)` keeps
  the session alive through events observed inside the window. When the
  12-second deadline expires the actor closes the window, calls
  `reconnecting()`, shuts the connection down and reports
  `transport_failed`, so a persistently broken underlay still fails closed.
- `tool/tests/test_gate_vpngate_underlay.py` gains cases covering the
  single-open deadline and the CONNECTED hold; `.github/workflows/gate-build.yml`
  adds a `VPN Gate underlay grace tests` step to the Windows job
  (`cargo +1.97.1 test --locked --release -p gate-transport --lib
  vpngate::tests::underlay_grace --target x86_64-pc-windows-msvc`) so a
  regression fails the build in minutes. Commit `9a0b0c7` (feature),
  `de7ecef` (version 1.0.85). Verify run 50905907727 passed.
- Release: full build 50906776006 passed all four jobs (Render README artwork
  skipped as before). Artifacts: zip 30,035,126 B
  `8b07f3783438cfc32c3e5fd7d67c524d2da3b7cf390ac275b93e734123721a6d`,
  apk 20,983,084 B
  `3b9f6486cc6626a149bbf321a80454147136f4f113bed2a14a5b3a5ab6e092d5`,
  setup 21,365,636 B
  `abbf8c381cfdf89f3d8c9e8dfe20b407e0215187cd4edb5ed8df0fe58e19092b`,
  latest.json 792 B
  `f087fb7f17838841b2508334494b1ec28d667c4b9b3371a6d100fffe626acf93`,
  notes 3,386 B
  `887d57eb38e14851a39a6ff1dffa42b165daa42be3f1a0a07b35890de73c138d`.
  GitHub release 491952517 (v1.0.85) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50906776006` with backup
  `/srv/gate-backups/gate-1.0.85-before-50906776006`. Public read-back
  (`_release/gate-1.0.85/public-verification.txt`, 128 lines): manifest
  1.0.85 with 2 artifacts, zip and apk HTTP 200 with server-side sha matched
  the host, notes `/notes/1.0.85/` 3,386 B, pool 200 (675 servers,
  commit `d98533364f64f52b9f17751dc194c19f7f41fccb`, generated 2026-12-21T23:00:37.989Z), cn.dat 238,553 B,
  gate-dist.service active and host files matched the declared sha.

## 1.0.84 - the connect dial borrows the switched-on switch green

- `apps/gate_gui/lib/core/gate_theme.dart` drops the separate `action` fill
  (0xFF22B573) and points both `GateTokens._light` and `GateTokens._dark`
  `actionFill` at `GateColors.toggleOn` (0xFF83E2BA), the exact green of a
  switched-on switch track such as the local proxy SOCKS5 switch. The dark
  ink `onAction` (0xFF06331A) stays and now reads at 9.06:1 on the dial; the
  `toggleOn` doc notes it fills the Connect dial too.
- `apps/gate_gui/test/connect_dial_color_test.dart` pins
  `tokens.actionFill == GateColors.toggleOn` in both themes and adds a case
  asserting the resolved selected switch track equals `tokens.actionFill`;
  `tool/tests/test_gate_connect_dial_color.py` checks both `actionFill`
  lines, the removed old fills and the new switch-track assertion. Commits
  `c4ce0cb` (feature), `7cccebf` (version 1.0.84). Verify run 50617439511
  passed.
- Release: full build 50618037849 passed all four jobs (Render README artwork
  skipped as before). Artifacts: zip 30,037,559 B
  `502ea3522c1cafa036041dd805c6f21b90520930393a96b77812acd45b3dea60`,
  apk 20,983,056 B
  `44a5b150dd812dc82c0f1285efede783be5c0d1736b36a74f4e7e7e11a548cc2`,
  setup 21,367,325 B
  `a740387c7131111172f6e38cd676c6cceafb116ba35a86ffcda42c6446718012`,
  latest.json 792 B
  `f002dfd2e4f48d7ece0e35705e1bc869a5b5edbea6f3b8c9cce2520c9722f0f0`,
  notes 3,386 B
  `81a6ecceafd2dff850429f2e900991e60f28085a36ef1a12c3ed02ffee2c2456`.
  GitHub release 489973874 (v1.0.84) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50618037849` with backup
  `/srv/gate-backups/gate-1.0.84-before-50618037849`. Public read-back
  (`_release/gate-1.0.84/public-verification.txt`, 125 lines): manifest
  1.0.84 with 2 artifacts, zip and apk HTTP 200 with server-side sha matched
  the host, notes `/notes/1.0.84/` 3,386 B, pool 200 (541 servers,
  commit `99e17de2f007f1e895d53f1e50ba2f95bc9a2ace`, generated 2026-12-20T12:00:41.134Z), cn.dat 238,553 B,
  gate-dist.service active and host files matched the declared sha.

## 1.0.83 - account rows that can be made active show a chevron

- `apps/gate_gui/lib/screens/profiles_screen.dart` in `_ManagedAccountRow`
  adds, before the row menu and only when `!selected`, `const SizedBox(width:
  GateSpace.xs)`, `ExcludeSemantics(child: Icon(LucideIcons.chevronRightDir,
  size: 16, color: theme.colorScheme.onSurfaceVariant))` so rows that switch
  the active account on tap read as openers; the selected row stays plain.
  New `apps/gate_gui/test/profile_row_chevron_test.dart` (checks the arrow
  sits inside `profile-activate-work` and that the accounts page shows one
  arrow in total; settles the 150 ms scene refresh timer before finishing);
  guard `tool/tests/test_gate_profile_row_chevron.py` (3 cases); workflow step
  "Profile row chevron" plus `test/profile_row_chevron_test.dart` in the
  Flutter test list. Commits `cadb904` (feature), `bf293a1` (version 1.0.83).
  Verify run 50602692312 passed (the only try after the guard landed).
- Release: full build 50603328244 passed all four jobs (Render README artwork
  skipped as before). Artifacts: zip 30,034,212 B
  `5d29360b7a5e0ad753ea776c8e39df647c3faef1b8f4bac681ebfdc38d5e294e`,
  apk 20,983,036 B
  `48c86927175e3e1a012b54e202d0eef5d9cf6e4a4bdcaf05b72a93e59fd2f521`,
  setup 21,368,081 B
  `1fddec4b61d7f0fec03ca74b530e0eda9d1b98efd248e85b8ff8a68440186659`,
  latest.json 792 B
  `83bfcee9da516db0df6e78142ce046df3d2049c37b177aa1b9851752445de366`,
  notes 3,386 B
  `050462635ed3d1d687cf9458c304cdb240777217100976a48af02988002231e4`.
  GitHub release 489866997 (v1.0.83) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50603328244` with backup
  `/srv/gate-backups/gate-1.0.83-before-50603328244`. Public read-back
  (`_release/gate-1.0.83/public-verification.txt`, 122 lines): manifest
  1.0.83 with 2 artifacts, zip and apk HTTP 200 with server-side sha matched
  the host, notes `/notes/1.0.83/` 3,386 B, pool 200 (539 servers,
  commit `929aa16581b721de785ea894a4de931548f83001`, generated 2026-12-20T09:20:25.194Z), cn.dat 238,553 B,
  gate-dist.service active and host files matched the declared sha.

## 1.0.82 - Home marks its clickable readouts with chevrons

- `apps/gate_gui/lib/widgets/home/home_hero.dart` `_AccountEyebrow` adds a
  trailing `const SizedBox(width: GateSpace.xxs), Icon(LucideIcons.chevronDown,
  size: 16, color: muted),`; `apps/gate_gui/lib/widgets/home/home_scenario.dart`
  and `home_endpoint_subscription.dart` desktop rows end with
  `ExcludeSemantics(child: Icon(LucideIcons.chevronRightDir, size: 16, color:
  muted))`. New `apps/gate_gui/test/home_affordance_test.dart` (desktop shows the
  down chevron on the account opener and the right chevron on the scene opener;
  phone keeps plain readouts); guard `tool/tests/test_gate_home_affordance.py`
  (4 cases); workflow step "Home readout affordance" plus
  `test/home_affordance_test.dart` in the Flutter test list. Commits `0836f3f`
  (feature), `d542de5` (widget test settles the 150 ms scene refresh timer that
  `apps/gate_gui/lib/state/scenarios_controller.dart:101` schedules), `86dc72e`
  (version 1.0.82). Verify run 50600422599 failed first (desktop test ended with
  a pending `Timer`), run 50600923549 passed.
- Release: full build 50601326129 passed all four jobs (Render README artwork
  skipped as before). Artifacts: zip 30,034,751 B
  `51aa7f07938068f6e9fe32cc3a06f59a1de7a23208e323d422ee73835d9dca0a`,
  apk 20,982,780 B
  `339a1fa043cdfa666263fc3aac9b8c9e8693962b2edae46dcea125a44f6bd8ad`,
  setup 21,367,973 B
  `ce578dc1170fb9953ce819982b729febdefcf5b460c7e4c35fab9481e94f8ffb`,
  latest.json 792 B
  `8c6a6a56b2ac824dc873e310833740aa9bff53c6fd9a5234861c77a0bab61bed`,
  notes 3,386 B
  `ceb697c284bebacf8df896766b19ac190fac8bfbf27559839f275f8b15189ba2`.
  GitHub release 489845349 (v1.0.82) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50601326129` with backup
  `/srv/gate-backups/gate-1.0.82-before-50601326129`. Public read-back
  (`_release/gate-1.0.82/public-verification.txt`, 119 lines): manifest 1.0.82
  with 2 artifacts, zip and apk HTTP 200 with server-side sha matched the
  host, notes `/notes/1.0.82/` 3,386 B, pool 200 (538 servers, commit
  `08dd896b5116d7b3aed7add05f7c35d5582e3020`, generated
  2026-12-20T08:50:41.114Z), cn.dat 238,553 B, gate-dist.service active and
  host files matched the declared sha.

## 1.0.81 - a manual update check reports inside the update card

- `apps/gate_gui/lib/state/app_controller.dart` adds `String? updateCheckSummary;`
  (cleared at the start and end of every update check) and `apps/gate_gui/lib/
  screens/settings_screen.dart` renders the outcome inside `_UpdateActions` as
  `ValueKey('update-check-result')` while the top banner is skipped for that
  same text; `apps/gate_gui/lib/screens/settings_screen.dart` imports are sorted
  (`gate_dialog.dart` before the linux/macos service sections). Tests in
  `apps/gate_gui/test/settings_update_result_test.dart` (up to date, available
  release, failed check); guard `tool/tests/test_gate_update_result.py`
  (4 cases); workflow step "Update check result" plus
  `test/settings_update_result_test.dart` in the Flutter test list and
  `lib/screens/settings_screen.dart` in the analyze list. Commits `f5fc96f`
  (feature), `a1c8472` (test keeps the available case off cached package IO),
  `c1e5c27` (sorted settings imports), `6ea0cf9` (version 1.0.81). Verify runs
  50592592001 and 50593218837 failed first (available test waited on real
  `cachedPackage` file IO inside FakeAsync; then `directives_ordering` info at
  settings_screen.dart:13); run 50593948901 passed.
- Release: full build 50596583984 passed all four jobs (Render README artwork
  skipped as before). Artifacts: zip 30,037,434 B
  `182c25f7792983cc57083c1fd58b0f0a4da1d9697131c5782c694db0685cd3d3`,
  apk 20,983,328 B
  `6c86a90d26520aeb0a1f48491d395c36612c9a0ce144d087406378e6d74b5cf5`,
  setup 21,369,036 B
  `4c55651d968524d7d3947c2cb44cbcdc6f6f4f8ddd321ea07f9f6ec2a19f5273`,
  latest.json 792 B
  `5dd90837bbe9d81ccd463fe5c1a8aba3fd444fac0141b6d6d278dd33b4644bce`,
  notes 3,386 B
  `c4b8976ab04f44cd7491814c1252499289d7c65a51def27631870b663d9354d9`.
  GitHub release 489814955 (v1.0.81) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50596583984` with backup
  `/srv/gate-backups/gate-1.0.81-before-50596583984`. Public read-back
  (`_release/gate-1.0.81/public-verification.txt`, 116 lines): manifest 1.0.81
  with 2 artifacts, zip and apk HTTP 200 with server-side sha matched the
  host, notes `/notes/1.0.81/` 3,386 B, pool 200 (542 servers, commit
  `b32c432c62eb8fdd976a2a02182516d253661a18`, generated
  2026-12-20T08:00:44.925Z), gate-dist.service active. Releases 1.0.46..1.0.80
  stayed valid plus anchors 1.0.45, 1.0.36, 1.0.10; backups kept for
  1.0.58..1.0.81.

## 1.0.80 - Home shows the session round-trip time

- `apps/gate_gui/lib/widgets/home/home_hero.dart` imports
  `../../models/network_quality_models.dart` and `../listenable_selector.dart`,
  adds `_LatencyReading` / `_latencyReading(AppController app)` reading
  `app.quality.latest?.metrics` (`latestRttMilliseconds` /
  `latestRttAvailability` via `availableMetric`), and renders the `nq_rtt`
  metric in `_DesktopSessionReadout` plus a compact segment in
  `_CompactSessionLine` through `ListenableSelector<_LatencyReading>` listening
  to `[controller, controller.quality]`. Tests in
  `apps/gate_gui/test/home_latency_test.dart` (desktop and phone); guard
  `tool/tests/test_gate_home_latency.py` (5 cases); workflow step
  "Home latency readout". Commits `e77c58c` (feature), `94e84ff` (missing
  import fix), `225e4dd` (version 1.0.80). Verify run 50574375241 passed after
  the first verify run 50573392394 failed on the missing ListenableSelector
  import.
- Release: full build 50574829231 passed all four jobs. Artifacts: zip
  30,035,862 B
  `5b69a4fbe7c04b0c4f744b6d4e5ae8ae298e5dfdd6e47196db4e0bfcffc7e2ff`,
  apk 20,982,812 B
  `fc3886c3ac112b44265bc93a1f114229a1b5d642b2c3030ff048f2ae5319a5df`,
  setup 21,366,035 B
  `b80fc1ee5c3b38e0cf6ddc22cbef1ebe6473ba318c34a3a4d8962d9801655a21`,
  latest.json 792 B
  `6b0d961e230ac1800fa6ee26cea6b5c73dd552c7a77f920b4453fe78fc15957f`,
  notes 3,386 B
  `1973ab27a4137b79a46149eb1fbd055cffc22ea110ae51a10b13ff5aa199f29c`.
  GitHub release 489682712 (v1.0.80) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50574829231` with backup
  `/srv/gate-backups/gate-1.0.80-before-50574829231`. Public read-back
  (`_release/gate-1.0.80/public-verification.txt`, 113 lines, 6,357 B):
  manifest 1.0.80 with 2 artifacts, zip and apk HTTP 200 with server-side sha
  matched the host, notes `/notes/1.0.80/` 3,386 B, pool 200 (507 servers,
  commit `c7e8260f59e507a7dfbd92854e9b3130f35de953`, generated
  2026-12-20T04:01:05.582Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Releases 1.0.46..1.0.79 stayed valid plus anchors 1.0.45, 1.0.36,
  1.0.10; backups kept for 1.0.58..1.0.80.

## 1.0.79 - the save bar tooltip names Ctrl+S on desktop

- `apps/gate_gui/lib/widgets/save_changes_bar.dart` now builds the primary
  save button from a single `saveText`, wraps it in
  `Tooltip(message: '$saveText · ${modifier}S')` when
  `desktopShortcutModifier` is set and no save is running (Windows/Linux
  "Ctrl+S", macOS "⌘S"), leaving Android and TV with the plain button. Widget tests
  in `apps/gate_gui/test/home_connect_shortcut_test.dart` cover the Windows
  tooltip and the Android plain button; guard
  `tool/tests/test_gate_home_shortcut.py` extended to 6 cases. Commit
  `8ee7a0d` (feature), `b47f478` (version 1.0.79). Verify run 50564963413
  passed.
- Release: full build 50566654941 passed all four jobs (Android, Windows,
  Regression, Collect). Artifacts: zip 30,031,127 B
  `4db10a2f7e5f6f4e84271226d1158b129cc5dbfd16f892c3b2e0abaf1af36576`,
  apk 20,981,228 B
  `640196c2fc916eedae250cf8b0ab773e3dead5afc1492b68e9980ff5967ca1ac`,
  setup 21,370,785 B
  `c776c0670f3c78013c430bb54eb386e083d8abf762749b913fa8414c35263f10`,
  latest.json 792 B
  `a0dd7b7cdf48b7fec215ed8f5c207104e3aa2b3d730046a8dd35d1d58e5b6b99`,
  notes 3,386 B
  `9ea9cd958bb532815c533a8a0b93be4d9ddc7922c1331a66d9fb94a615cf29c5`.
  GitHub release 489636068 (v1.0.79) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50566654941` with backup
  `/srv/gate-backups/gate-1.0.79-before-50566654941`. Public read-back
  (`_release/gate-1.0.79/public-verification.txt`, 110 lines): manifest 1.0.79
  with 2 artifacts, zip and apk HTTP 200 with server-side sha matched the
  host, notes `/notes/1.0.79/` 3,386 B, pool 200 (568 servers, commit
  `f00643604650f0d3d7938a372171fbe097d7a4c2`, generated
  2026-12-20T02:20:54.121Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Releases 1.0.46..1.0.78 stayed valid (all HTTP 200) plus anchors
  1.0.45, 1.0.36, 1.0.10; backups kept for 1.0.58..1.0.79.

## 1.0.78 - the dial tooltip names the connect shortcut on desktop

- `apps/gate_gui/lib/widgets/desktop_shortcuts.dart` gained
  `String? get desktopShortcutModifier` (null on touch platforms, "Ctrl+" on
  Windows and Linux, "⌘" on macOS). `apps/gate_gui/lib/screens/shell_screen.dart`
  now uses it for the rail tooltip prefix, and
  `apps/gate_gui/lib/widgets/connection_ring.dart` wraps the dial in a
  `Tooltip(message: '${widget.label} · ${modifier}Enter')` on desktops (the
  label stays "Connect"/"Disconnect" while Android and TV keep no tooltip).
  `apps/gate_gui/test/home_connect_shortcut_test.dart` asserts the tooltip
  text "Connect · Ctrl+Enter" on Windows; guard `tool/tests/test_gate_home_shortcut.py`
  extended to 5 cases. Commit `941cef7` (feature), `a8e207a` (version 1.0.78).
  Verify run 50563483433 passed.
- Release: full build 50563817496 passed all four jobs (Android, Windows,
  Regression, Collect). Artifacts: zip 30,033,665 B
  `db7e0c91f9346b66238402dd73e124b90bdad64dd0408e15ae0befeaa7e260ac`,
  apk 20,981,260 B
  `edf39fea88ccf80e6d67499102b85547edb837bf9cbbf3eb0ab6f900f19934e6`,
  setup 21,367,825 B
  `e788b11a03597bb8c6e1711e9957b8195fb27719a5e50b13681f2fbc5e806dfe`,
  latest.json 792 B
  `985befd1e8275580acd5de53604b90d37a515979cf1890b5758c60bee44dd6b8`,
  notes 3,386 B
  `d560f6fdbc476de2ae5ec885319a1732db5be7e4f79f1a0424466ddb0f24802c`.
  GitHub release 489626445 (v1.0.78) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50563817496` with backup
  `/srv/gate-backups/gate-1.0.78-before-50563817496`. Public read-back
  (`_release/gate-1.0.78/public-verification.txt`, 107 lines): manifest 1.0.78
  with 2 artifacts, zip and apk HTTP 200 with server-side sha matched the
  host, notes `/notes/1.0.78/` 3,386 B, pool 200 (567 servers, commit
  `40383558552ce5fa5f8a7783bcd5a7417d65c3c8`, generated
  2026-12-20T02:11:11.089Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Releases 1.0.46..1.0.77 stayed valid (all HTTP 200) plus anchors
  1.0.45, 1.0.36, 1.0.10; backups kept for 1.0.58..1.0.78.

## 1.0.77 - Ctrl+Enter on Home flips the connection, and the rail tooltips name their shortcuts

- `apps/gate_gui/lib/widgets/home/home_hero.dart` now wraps the hero in
  `PageShortcut(activator: primaryDesktopShortcut(LogicalKeyboardKey.enter),
  onInvoke: _activate(context, view), ...)`, and the dial's `onPressed` calls
  the same `_activate`, so Ctrl+Enter (Cmd+Enter on macOS) starts, cancels,
  retries and connects exactly like pressing the dial; Android and TV ignore
  it. `apps/gate_gui/lib/screens/shell_screen.dart` builds its navigation
  tooltips from a `tips` list that appends the shortcut the rail already
  listens for ("Home · Ctrl+1" ... "Settings · Ctrl+4", "⌘1" on macOS) while
  touch platforms keep plain labels. Widget test
  `apps/gate_gui/test/home_connect_shortcut_test.dart` (3 cases: shortcut
  drives connect and disconnect, desktop tooltips name the keys, Android keeps
  plain labels) and guard `tool/tests/test_gate_home_shortcut.py` (workflow
  step "Home connect shortcut"). Commits `612d9b5` (feature), `b737676`
  (reset the platform override inside each widget test), `78bb252` (version
  1.0.77). Verify run 50558863191 passed.
- Release: commits `612d9b5`, `b737676`, `78bb252`. Full build 50559519864
  passed all four jobs (Android, Windows, Regression, Collect). Artifacts:
  zip 30,036,259 B
  `146eeb01e0ed5107bf3999da3048689972a70aefddd78228b94463c2f8ed1c7f`,
  apk 20,981,188 B
  `e33a24a1e059db4d6b0a064b587e02f16cbf091ac87faa0f44bee1aa6064ceef`,
  setup 21,369,398 B
  `0f136b59ebef8f79340cb434f19c2675af6a5ce7088bd4ff824a391e0928179f`,
  latest.json 792 B
  `abd4477b78a0fe181d81d58046840c4f1c2ef722d19d7cdcab4fa14b6fff4065`,
  notes 3,386 B
  `d6d377f8263efd6dbbac414697b38eb3c7c13dc727989bc75f645a44a7c3a108`.
  GitHub release 489592574 (v1.0.77) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50559519864` with backup
  `/srv/gate-backups/gate-1.0.77-before-50559519864`. Public read-back
  (`_release/gate-1.0.77/public-verification.txt`, 104 lines): manifest 1.0.77
  with 2 artifacts, zip and apk HTTP 200 with server-side sha matched the
  host, notes `/notes/1.0.77/` 3,386 B, pool 200 (553 servers, commit
  `7fc9d1fc145391f1f762938ad5a22cf74f095f46`, generated
  2026-12-20T01:00:33.717Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Releases 1.0.46..1.0.76 stayed valid (all HTTP 200) plus anchors
  1.0.45, 1.0.36, 1.0.10; backups kept for 1.0.58..1.0.77.

## 1.0.76 - the navigation calls the local proxy and per-app VPN by their own names

- The UX review found the word "Proxy" doing three jobs in one rail: the
  Android per-app VPN row, the local HTTP/SOCKS listener page, and the route
  action that sends an app through Gate. `apps/gate_gui/lib/core/l10n/*.dart`
  now names the local listener "Local proxy" (zh_CN "本机代理", zh_HK/zh_TW
  "本機代理", ja "ローカルプロキシ", ko "로컬 프록시", ru "Локальный прокси",
  uk "Локальний проксі"; all 21 catalogues) for both `nav_proxy` and `proxy`,
  and the Android per-app screen "Per-app VPN" (zh_CN "分应用 VPN", zh_HK
  "按應用程式 VPN", zh_TW "個別應用程式 VPN") for `per_app_proxy`, with
  `per_app_proxy_on` becoming "VPN in {count} apps" (zh_CN "{count} 个应用使用
  VPN") and `per_app_proxy_enable` "VPN only in selected apps" (zh_CN "仅让选中
  的应用使用 VPN"). `apps/gate_gui/lib/core/ux_refinements.dart` changes the
  three Chinese route actions from "代理" to "经 Gate". Tests updated to the
  new words: `app_test.dart`, `page_consistency_test.dart`. Guard
  `tool/tests/test_gate_proxy_name.py` (workflow step "Proxy names") pins the
  21 catalogues, the navigation title parity, the Chinese route action and the
  widget expectations. Commit `fa9b160`, verify run 50552402155 passed.
- Release: commits `fa9b160`, `3831f74` (version 1.0.76). Full build
  50553301891 passed all four jobs (Android, Windows, Regression, Collect).
  Artifacts: zip 30,035,449 B
  `068b0aef7073dc80d0c9328b751917945a2454fe621a6ec4510a0ab59bab7585`,
  apk 20,981,172 B
  `c011343ecccf78fbdca6a0f17d6361655d083de25620d8ebf4bea848b9d64128`,
  setup 21,364,389 B
  `ce6bc18799fe473a49d7cca1172073405458b4067b05ffbc6197a1d7de8595d9`,
  latest.json 792 B
  `a3b2ee54772ad4c4b1cbed041e2e304bf8806e1d3d193653224f2c510645d3f9`,
  notes 3,386 B
  `7c39a2558fddce38ba58340c62449104bff5e15e87d8599ee837ba0921c0b156`.
  GitHub release 489551298 (v1.0.76) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50553301891` with backup
  `/srv/gate-backups/gate-1.0.76-before-50553301891`. Public read-back
  (`_release/gate-1.0.76/public-verification.txt`, 101 lines): manifest 1.0.76
  with 2 artifacts, zip and apk HTTP 200 with server-side sha matched the
  host, notes `/notes/1.0.76/` 3,386 B, pool 200 (589 servers, commit
  `680e19366adff45a04ebbad2fd6330d57b8732f8`, generated
  2026-12-19T23:51:02.625Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Releases 1.0.46..1.0.75 stayed valid (all HTTP 200) plus anchors
  1.0.45, 1.0.36, 1.0.10; backups kept for 1.0.58..1.0.76.

## 1.0.75 - the home chain switch explains itself and the last Android refusals get their own words

- The UX review found that switching the chain on from the home page without an
  exit selected jumped to the chain page without a word
  (`apps/gate_gui/lib/widgets/home_desktop_controls.dart` `_chain`). It now
  sets the controls error first: `home_chain_needs_exit` ("Choose an exit
  server first, then switch the chain on.") when no exit is picked and
  `home_chain_source_unavailable` when this device does not offer the chosen
  chain source, then opens the chain page as before. Both keys are in all 21
  catalogues; `home_desktop_controls_test.dart` covers the tap, and guard
  `tool/tests/test_gate_chain_hint_copy.py` (workflow step "Chain hint copy")
  pins the order and the copy. Commit `6e1e57b`, verify run 50544028252 passed.
- Five Android refusals that never reached a Gate prompt had no words of their
  own (`CONFIRMATION_REQUIRED`, `INVALID_PROFILE`,
  `PROTON_RESULT_UNCONFIRMED`, `TERMS_NOT_ACCEPTED`,
  `WARP_IDENTITY_REQUIRED`). `apps/gate_gui/lib/core/user_facing_errors.dart`
  maps `CONFIRMATION_REQUIRED` to the new `diag_fix_confirm_action`,
  `TERMS_NOT_ACCEPTED` to the new `diag_fix_accept_terms`,
  `PROTON_RESULT_UNCONFIRMED` to `diag_fix_retry` and
  `WARP_IDENTITY_REQUIRED` to `diag_fix_refresh_or_replace_identity`;
  `INVALID_PROFILE` keeps the default remedy because every emitter points at
  a payload the user cannot correct. Each `diag_fail_*` message and both new
  remedy lines are in all 21 catalogues. `user_facing_errors_test.dart` covers
  all five codes, and guard `tool/tests/test_gate_orphan_copy.py` (workflow
  step "Orphan failure copy") pins the catalogues, the mapping and that the
  Kotlin emitters still send those codes. Commit `b9d1055`, verify run
  50548014745 passed.
- Release: commits `6e1e57b`, `b9d1055`, `18ce137` (version 1.0.75). Full
  build 50548518462 passed all four jobs (Android, Windows, Regression,
  Collect). Artifacts: zip 30,032,925 B
  `450f9ddeef0b6d652047eb804a7f4ec1a660cb23b61321689b4c78ad62e764d7`,
  apk 20,981,024 B
  `22740bd7b188e6a9eca55aba65e723c69a6d387d79f4384db254efce18ca18ed`,
  setup 21,367,001 B
  `fdae3ae31dc928644d8512b83c8a1e67a49708fb543f1661380f3ee0b5eb8018`,
  latest.json 792 B
  `92b5f745987337e031f84714e7191dee577b98437dadeebfc832a894552976d6`,
  notes 3,386 B
  `1e6d1ef96e6fcf0b4d479374b51f3da50552ad5030e361728f5918a56e561667`.
  GitHub release 489531116 (v1.0.75) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50548518462` with backup
  `/srv/gate-backups/gate-1.0.75-before-50548518462`. Public read-back
  (`_release/gate-1.0.75/public-verification.txt`, 98 lines): manifest 1.0.75
  with 2 artifacts, zip and apk HTTP 200 with server-side sha matched the
  host, notes `/notes/1.0.75/` 3,386 B, pool 200 (588 servers, commit
  `378fdaf45dbedc1ddfeab49c3cdb8b11d5425fb1`, generated
  2026-12-19T23:10:54.193Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Releases 1.0.46..1.0.74 stayed valid (all HTTP 200) plus anchors
  1.0.45, 1.0.36, 1.0.10; backups kept for 1.0.58..1.0.75.
- Next round already committed on top of this release: `fa9b160 fix(gate):
  call the local proxy and per-app VPN by their own names` renames the
  navigation entry and page title from "Proxy" to "Local proxy" (zh_CN
  "本机代理", all 21 catalogues), the per-app screen from "Per-app proxy" to
  "Per-app VPN" (zh_CN "分应用 VPN") with its on/enable lines, and the
  Chinese "Through Gate" route action from "代理" to "经 Gate"; guard
  `tool/tests/test_gate_proxy_name.py` (workflow step "Proxy names") pins the
  separation and the updated widget expectations.

## 1.0.74 - a VPN Gate tunnel holds across a brief underlay reconnect

- Reported by the owner (2026-12-20 03:35): with a chain enabled, a VPN Gate
  node that is online still drops. Root cause found by the chain-stability
  review: `crates/gate-transport/src/vpngate.rs` treated any underlay health
  change that was not `Connected` (for example WARP re-pathing for a moment)
  as a fatal transport failure and tore down the established OpenVPN session
  for a full VPN Gate redial.
- `crates/gate-transport/src/vpngate.rs` now holds an established session for
  `UNDERLAY_RECONNECT_GRACE` (12 s): a `Reconnecting` (or other non-failed)
  underlay change with `self.connected` set arms a grace deadline and calls
  the existing `publish_connected()`, which withholds packet admission while
  the underlay is not connected; when the underlay returns to `Connected`
  within the grace the deadline is cleared and the same session is resumed.
  When the grace expires with the session still connected, the tunnel is
  torn down and redialled as before; a `Failed` underlay stays fatal at
  once. The `Connected` and expiry branches only act while `self.connected`
  so the initial setup stage is not overwritten and a stale deadline cannot
  tear down a redial. Guard `tool/tests/test_gate_vpngate_underlay.py`
  (workflow step "Underlay reconnect grace") pins the grace constant, the
  hold branch and the expiry teardown, and that the old immediate teardown
  is gone.
- Release: commits `e741458` (underlay grace), `ec44d18` (version 1.0.74).
  Verify run 50541957619 passed; full build 50542514874 passed all four jobs
  (Android, Windows, Regression, Collect), confirming the Rust change builds.
  Artifacts: zip 30,023,240 B
  `4ff15ebec6fcfc598176de579d8962960a6d25f15ee7c8a766e23f38b10875dc`,
  apk 20,970,336 B
  `6283dd5b40b50898a1cf65cb53c5c2366626cb1e6a10a29b7b45ee484e0e093d`,
  setup 21,360,350 B
  `a6a01c8dfb70bcbbabc501ed1c558c8e6b4a7d2e4b6d08ca4b5dbe2f604f00bf`,
  latest.json 792 B
  `a6ce1bab90efbf41a4a30bf1e27a2ddb423a67e874542b9182eef9b645f35436`,
  notes 3,386 B
  `4ada830bfe57d0d8d8d44cd9beb2c45fec6aa7771c8f42b334b01b62b0487a0f`.
  APK certificate `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`
  (`C=CN,O=Gate,CN=Gate Release`). GitHub release 489483040 (v1.0.74) in
  skykov/gate-dist. Deployed from `/tmp/gate-final-50542514874` with backup
  `/srv/gate-backups/gate-1.0.74-before-50542514874`. Public read-back
  (`_release/gate-1.0.74/public-verification.txt`, 5,469 B, 95 lines):
  manifest 1.0.74 with 2 artifacts, zip and apk HTTP 200 with server-side sha
  matched the host, notes `/notes/1.0.74/` 3,386 B, pool 200 (553 servers,
  commit `723496a62f1cc45e7f3c10f8cc70e2117a703058`, generated
  2026-12-19T22:00:45.406Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Releases 1.0.46..1.0.73 stayed valid (all HTTP 200) plus anchors
  1.0.45, 1.0.36, 1.0.10; backups kept for 1.0.58..1.0.74.
- Next round already committed on top of this release: `6e1e57b fix(gate):
  say why the home chain switch opens the chain page` (verify run 50544028252
  passed) adds `home_chain_needs_exit` / `home_chain_source_unavailable` to
  all 21 catalogues so the home shortcut explains the jump instead of moving
  silently.

## 1.0.73 - a lighter connect dial and a localised user guide entry

- Night request from the owner (2026-12-20 03:35): the home connect dial's
  green is too deep, make it lighter; also start a full day of expert-guided
  optimisation. The version that was current then, 1.0.72, was copied to
  `_backup/gate-1.0.72-20261220-0335` and tagged `v1.0.72-backup` before any
  change.
- Connect dial: the idle dial was painted with the light-theme primary green
  (`GateColors.ember`, 0xFF0B8042), the same deep green used for text links
  and focus rings. `apps/gate_gui/lib/core/gate_theme.dart` now carries a
  dedicated pair on `GateColors`: `action = Color(0xFF22B573)` and
  `onAction = Color(0xFF06331A)`, exposed as `GateTokens.actionFill` /
  `actionOn` (light: `actionFill = GateColors.action`; dark: `actionFill =
  GateColors.emberLight`; `actionOn = GateColors.onAction` in both). The
  light fill sits at 5.30:1 contrast with its ink and is brighter than the
  primary; the dark fill sits at 8.71:1. `apps/gate_gui/lib/widgets/
  connection_ring.dart:213-218` paints the idle dial with `tokens.actionFill`
  / `tokens.actionOn`; an engaged dial keeps `surfaceContainerHigh` and the
  focus ring keeps `colorScheme.primary`. New widget test
  `apps/gate_gui/test/connect_dial_color_test.dart` pins both token sets and
  the painted `Material` colour; guard `tool/tests/
  test_gate_connect_dial_color.py` (workflow step "Connect dial colour")
  keeps the stronger primary on text and focus and the test in the Flutter
  regression list.
- Settings guide entry: the "User guide" row in settings was two hard-coded
  Simplified Chinese (garbled) literals in `apps/gate_gui/lib/screens/
  settings_screen.dart`; it now reads `strings.get('guide_title')` and
  `strings.get('guide_subtitle')`, with translations added to all 21 locale
  catalogues (en "User guide" / "How each feature works and how to
  troubleshoot", zh_CN "使用文档" / "每个功能的操作方式与排障思路"). Guard
  `test_the_settings_entry_is_localised` in `tool/tests/
  test_gate_user_guide_layout.py` pins the lookup and the English copy.
- Release: commits `a5b034e` (connect dial), `49c6c98` (guide entry),
  `2b4202d` (version 1.0.73). Verify run 50533884808 passed; full build
  50536399797 passed all four jobs. Artifacts: zip 30,022,752 B
  `aa8e553091d9e5bc4d0d16758cdf0d9df722609e954db6ffeda2b402f3d6b025`,
  apk 20,969,024 B
  `9a4a38d7ca60ba4c8b14c9195e616a6dc931ea835a7e2692e81084425d982c03`,
  setup 21,358,903 B
  `af8cba18b99e4dea6034301c309f781af7ee7d24f32d3cb8b72ab352ac926fe4`,
  latest.json 792 B
  `9dff4ac974fca4b711c70ba48458e6b2241d276211ec25b66265f62b77eb63f2`,
  notes 3,386 B
  `d3b7e620df3a540bfba9de94d4ded5d927416ea4e1a19a5ad0d9bded27f72dbd`.
  APK certificate `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`
  (`C=CN,O=Gate,CN=Gate Release`). GitHub release 489451152 (v1.0.73) in
  skykov/gate-dist. Deployed from `/tmp/gate-final-50536399797` with backup
  `/srv/gate-backups/gate-1.0.73-before-50536399797`. Public read-back
  (`_release/gate-1.0.73/public-verification.txt`, 5,321 B, 92 lines):
  manifest 1.0.73 with 2 artifacts, zip and apk HTTP 200 with server-side sha
  matched the host, notes `/notes/1.0.73/` 3,386 B, pool 200 (554 servers,
  commit `aa26cbfbcffcbfc4676b049a8c20b82d5aaaf60d`, generated
  2026-12-19T21:11:00.526Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Releases 1.0.46..1.0.72 stayed valid (all HTTP 200) plus anchors
  1.0.45, 1.0.36, 1.0.10; backups kept for 1.0.58..1.0.73.

## 1.0.72 - the in-app user guide reads as a document instead of settings rows

- User request (2026-12-19 evening, after the seventh round closed): "继续优化，
  你把使用文档里的排版做好". The in-app manual
  (`apps/gate_gui/lib/screens/user_guide_screen.dart`) was drawn with the
  settings-list grammar. Every section went through `ContentGroup` /
  `ContentList` (`apps/gate_gui/lib/widgets/common.dart:484-568`), so headings
  were 13 px grey `titleSmall` captions, a hairline `Divider` sat between every
  paragraph, list and note, body copy was 13 px, bullets were 4 px dots, step
  numbers were plain `1.` text in a 22 px box, the definition label column was
  a fixed 96 px (so "远端 VPN 验证" and "用当前设置更新" wrapped), and notes were
  12 px text on a colour wash.
- New layout: the page keeps the shared `SubPage` chrome but narrows the
  reading column to `_guideWidth = 880` (`contentWidth: _guideWidth`) and puts
  `GateSpace.xl` (32) between sections in a `PanelStack`. `_SectionView` renders
  the title in `theme.textTheme.headlineSmall` (19 px display face, w600)
  inside `Semantics(header: true)`, 12 px above the first block, and 12 px
  between blocks. `_GuideBlock` dispatches the same sealed `_Block` data to
  `_Para` (`bodyLarge` 14.5 px with `height: 1.7`), `_BulletsBlock` (5 px
  primary dots, 10 px gutter, 8 px between items), `_StepsBlock` (22 px circle
  badge with a primary 12% fill and w700 `labelMedium` number, 12 px gutter,
  10 px between items), `_TermsBlock` and `_NoteBlock` (tone foreground
  `tokens.caution` for warnings else `primary`, 8% fill, 22% border,
  `GateRadii.control`, 16 px `LucideIcons.triangleAlert` / `info` icon,
  `bodyMedium` at `height: 1.6`). `_TermsBlock` uses a `LayoutBuilder`: at
  width below `_stackBelow = 560` the label sits over its description, above
  it the label column is `(maxWidth * 0.24).clamp(120.0, 184.0)` with 16 px
  gutter and w600 labels, so long labels stop wrapping on desktop. No dividers
  remain in the manual.
- Tests: new widget test `apps/gate_gui/test/user_guide_test.dart` (four
  cases: headings are 19 px w600 and no `Divider` is drawn; definition rows
  align two-column at 900 px; rows stack without overflow at 390 px; notes
  carry the info and alert icons). New guard
  `tool/tests/test_gate_user_guide_layout.py` (workflow step "User guide
  reading layout") pins the width, heading face, absence of
  `ContentGroup`/`ContentList`/`ContentSection`, the clamped label column and
  the reading leading; `test/user_guide_test.dart` joined the Flutter
  regression test list. Local guards 17 tests OK; l10n parity OK.
- Release: commits `2002bca` (guide reading page), `236e31f` (version 1.0.72).
  Verify run 50487956264 passed; full build 50488395628 passed all four jobs
  (Regression checks, Android arm64-v8a, Windows x64, Collect artefacts).
  Artifacts: zip 30,019,840 B
  `6e0eb4914ff1387e25b3c3726634f71eaa548a4a0f970c5617208f9bc5759362`,
  apk 20,967,396 B
  `812c45c58da71f7baea5a4c03d11602e6a5963ad06973a33d9a89d004be49c61`,
  setup 21,358,036 B
  `697d663bac9b28e61c0e3393a0cbe693f4d6a1ab695724671575cc387d87cc7c`,
  latest.json 792 B
  `f569597043d07f1948b961f0951f7a7bfbb74038441194fdd5ec0ca0fa8bebe8`,
  notes 3,386 B
  `21f7ab6bfa7772ae6dd4a8f5d61359bb61a1545081c6f393b1a77c936c3d28ed`.
  APK certificate `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`
  (`C=CN,O=Gate,CN=Gate Release`). GitHub release 489094798 (v1.0.72) in
  skykov/gate-dist. Deployed from `/tmp/gate-final-50488395628` with backup
  `/srv/gate-backups/gate-1.0.72-before-50488395628`. Public read-back
  (`_release/gate-1.0.72/public-verification.txt`, 13,024 B, 284 lines):
  manifest 1.0.72 with 2 artifacts, zip and apk HTTP 200 with server-side sha
  matched the host, notes `/notes/1.0.72/` 3,386 B, pool 200 (556 servers,
  commit `cefe3ffff333eb1cb4bf4a381ea22c62d7aec81f`, generated
  2026-12-19T13:21:02.314Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Older releases stayed valid through 1.0.71 and 1.0.70 down to
  1.0.45, 1.0.36 and 1.0.10 (all HTTP 200); backups kept for 1.0.58..1.0.72.

## 1.0.71 - Android control requests that overlap or end mid-flight name their cause

- Goal round (2026-12-19, seventh round): the Android shell rejects a second
  control request while one is still running and reports a UI that closed
  mid-request. None of those codes had a catalogue entry in the 21 locales or
  an alias, so `userFacingFailure` fell through to `operation_failed`:
  `DISCONNECT_IN_PROGRESS` and `RECONFIGURE_IN_PROGRESS`
  (`VpnControlClient.kt:1695`, `:1611`), `CLEAR_ALL_IN_PROGRESS` (`:1762`),
  `CLEAR_ALL_CANCELLED` (`:1749`, `:1846`, `:1887`, `:1896`),
  `SENSITIVE_OUTPUT_IN_PROGRESS` (`MainActivity.kt:1053`),
  `SENSITIVE_OUTPUT_CANCELLED` (`MainActivity.kt:676`) and
  `DIAGNOSTICS_CANCELLED` (`MainActivity.kt:669`).
- Fix: six new `diag_fail_*` titles added to all 21 locale catalogues
  (`diag_fail_DISCONNECT_IN_PROGRESS`, `diag_fail_RECONFIGURE_IN_PROGRESS`,
  `diag_fail_CLEAR_ALL_IN_PROGRESS`, `diag_fail_CLEAR_ALL_CANCELLED`,
  `diag_fail_SENSITIVE_OUTPUT_IN_PROGRESS`,
  `diag_fail_SENSITIVE_OUTPUT_CANCELLED`); `engine_code_aliases.dart` maps
  `DIAGNOSTICS_CANCELLED` to the existing `DIAGNOSTIC_CANCELLED` entry;
  `user_facing_errors.dart` adds the six codes to the `diag_fix_retry`
  remediation arm. The Flutter test
  `apps/gate_gui/test/user_facing_errors_test.dart` ("Android control requests
  that overlap or close say so") checks the title and remedy in every locale,
  and the new guard `tool/tests/test_gate_control_copy.py` (workflow step
  "Control request copy") pins the copy, the remedy arm, the Android senders,
  the alias and the Flutter assertions. Local guards 29 tests OK; l10n parity
  OK.
- Release: commits `e8d7c20` (control copy), `1b2e6e3` (version 1.0.71).
  Verify run 50461368945 passed; full build 50461688553 passed all four jobs
  (Regression checks, Android arm64-v8a, Windows x64, Collect artefacts).
  Artifacts: zip 30,017,434 B
  `2314d123950633364cfc0165e1bda4cc0d48520e0ef2187dd22f50940eacddad`,
  apk 20,961,864 B
  `26e3a596000df21780155a3b4c3a41eaa9bb5a62ac2d590196ba77a6e7eb043b`,
  setup 21,355,841 B
  `6653071e1beccbcaeba2daf90001e5e0aa3fb5b49eb71634c39efa6463224c2f`,
  latest.json 792 B
  `acaca4b5179873758810ff676af5fe54fdbc1845160f4b48ea34ea6ad7f6cd5c`,
  notes 3,386 B
  `5dbacdbedb28188bb1cdfcfd33b9902381d2de15942f0700ce7688ebe6950863`.
  APK certificate `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`
  (`C=CN,O=Gate,CN=Gate Release`). GitHub release 488902296 (v1.0.71) in
  skykov/gate-dist. Deployed from `/tmp/gate-final-50461688553` with backup
  `/srv/gate-backups/gate-1.0.71-before-50461688553`. Public read-back
  (`_release/gate-1.0.71/public-verification.txt`, 12,498 B, 271 lines):
  manifest 1.0.71 with 2 artifacts, zip and apk HTTP 200 with server-side sha
  matched the host, notes `/notes/1.0.71/` 3,386 B, pool 200 (540 servers,
  commit `df3fc7406ef3e8f04e6ff044e5de5d5ad9c49253`, generated
  2026-12-19T08:30:40.010Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Older releases stayed valid through 1.0.70 down to 1.0.45, 1.0.36
  and 1.0.10 (all HTTP 200); backups kept for 1.0.58..1.0.71.

## 1.0.70 - scene failures name a busy store, a stale scene and a lost one

- Goal round (2026-12-19, sixth round): `scenarioErrorKey` in
  `apps/gate_gui/lib/core/scenario_errors.dart` mapped only eight codes and
  sent everything else to `scenario_save_failed`, so a busy scene store
  (`SCENARIO_BUSY`), a stale revision (`SCENARIO_STALE_REVISION`,
  `SCENARIO_PREVIEW_STALE`), a deleted scene (`SCENARIO_NOT_FOUND`), a
  storage refusal (`SCENARIO_STORAGE_UNAVAILABLE`, `SCENARIO_SAVE_FAILED`), a
  reused operation (`SCENARIO_OPERATION_REUSED`), a failed restore
  (`SCENARIO_RESTORE_UNAVAILABLE`), a failed list load (`SCENARIO_QUERY_FAILED`)
  and an invalid name (`SCENARIO_INVALID_NAME`) all read as one generic save
  failure.
- Fix: `scenarioErrorKey` maps those codes to eight new keys
  (`scenario_busy`, `scenario_stale_revision`, `scenario_preview_stale`,
  `scenario_not_found`, `scenario_storage_failed`,
  `scenario_operation_reused`, `scenario_restore_unavailable`,
  `scenario_query_failed`; `SCENARIO_INVALID_NAME` reuses the existing
  `scenario_validation_name`), added in all 21 locales of
  `apps/gate_gui/lib/core/l10n/scenarios.dart`, `scenarios_asia.dart` and
  `scenarios_europe.dart`. The Flutter test
  `apps/gate_gui/test/user_facing_errors_test.dart` ("scene failures name a
  busy store, a stale scene and a lost one") pins each mapped label against
  `scenario_save_failed` in every locale, and the new guard
  `tool/tests/test_gate_scenario_copy.py` (workflow step "Scene failure
  copy") pins the copy, the switch arms and the Flutter assertions.
- CI resilience: the full build run 50451706873 failed the Windows x64 job in
  `Update helper regression tests`: `windows::tests::portable_install_keeps_the_launcher_when_its_case_changes`
  panicked at `crates/gate-update/src/windows.rs:1773` with
  `install portable archive: Io(Os { code: 183, kind: AlreadyExists, message: "Cannot create a file when that file already exists." })`.
  `install_portable` and `begin_install` built their temporary directory
  names from the pid plus a millisecond or nanosecond clock stamp, so parallel
  callers in the same clock tick collided. Fix: `windows.rs` adds
  `TEMP_DIRECTORY_SEQUENCE` (`AtomicU64`) and `create_temp_directory(prefix)`,
  which retries `fs::create_dir` with a fresh sequence number up to
  `TEMP_DIRECTORY_ATTEMPTS = 16` times on `AlreadyExists`; both callers and
  the test helper `scratch_directory` now use it. Two new Windows tests pin
  it (`portable_installs_running_at_once_never_share_their_staging`,
  `a_leftover_staging_directory_does_not_block_the_next_install`), plus the
  new guard `tool/tests/test_gate_update_staging.py` (workflow step "Update
  staging directories"). Local guards 13 tests OK.
- Release: commits `67ffb85` (scene copy), `8bf49b5` (version 1.0.70),
  `ff57b09` (staging directories). Verify run 50451258775 passed; full build
  50454492485 passed all four jobs (Regression checks, Android arm64-v8a,
  Windows x64, Collect artefacts). Artifacts: zip 30,009,314 B
  `429f6dc3d45c26fa1feb74c4b22708cad72aa4411d9cdba9e4261cbf7cf3f080`,
  apk 20,958,220 B
  `18a248d47c68b831ba56d85dd49f2901ac5f5de5bd7bb0e0b111323ce79a26ed`,
  setup 21,351,242 B
  `c54c1738ac5b932672a12142fc9e5e96258aeba50c570c09752e4cb682044b33`,
  latest.json 792 B
  `26564f5282699ef956ff307aae561ed5b475f34d9b216c8d2cae5f16c5b2844b`,
  notes 3,386 B
  `c1b61d9614c30de1cd001e0e228ffc921a134952117c0f68c6d36f2abbfc3543`.
  APK certificate `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`
  (`C=CN,O=Gate,CN=Gate Release`). GitHub release 488854980 (v1.0.70) in
  skykov/gate-dist. Deployed from `/tmp/gate-final-50454492485` with backup
  `/srv/gate-backups/gate-1.0.70-before-50454492485`. Public read-back
  (`_release/gate-1.0.70/public-verification.txt`, 12,014 B, 259 lines):
  manifest 1.0.70 with 2 artifacts, zip and apk HTTP 200 with server-side sha
  matched the host, notes `/notes/1.0.70/` 3,386 B, pool 200 (509 servers,
  commit `56d72a99135e44af56ee1646bb1ad3fd90b6a7b5`, generated
  2026-12-19T07:10:35.191Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Older releases stayed valid through 1.0.69 down to 1.0.45, 1.0.36
  and 1.0.10 (all HTTP 200); backups kept for 1.0.58..1.0.70.

## 1.0.69 - subscription failures name a busy store, a failed save and an unconfirmed result

- Goal round (2026-12-19, fifth round): `subscriptionErrorLabel` mapped only
  the validation and probe codes and sent everything else to
  `sub_err_unavailable` ("Endpoint subscriptions are unavailable in this
  state."). The engine emits `SUBSCRIPTION_BUSY` when another settings change
  is still being written (`GateVpnService.kt:2770`),
  `SUBSCRIPTION_STORAGE_UNAVAILABLE` when the profile store could not be read
  or written (`GateVpnService.kt:2731`, `:2834`, `VpnControlClient.kt:537`,
  `:575`, `:600`, `:1842`, `AndroidEngineMethodHandler.kt:1961`),
  `SUBSCRIPTION_INVALID_REQUEST` (`GateVpnService.kt:2752`,
  `AndroidEngineMethodHandler.kt:495`), and
  `SUBSCRIPTION_RESULT_UNKNOWN` when the 25 s control reply timed out or the
  result could not be read back (`VpnControlClient.kt:537`,
  `engine_client.dart:796`), so the user was told the feature was unavailable
  instead of what actually happened.
- Fix: all 21 locale maps in
  `apps/gate_gui/lib/core/l10n/endpoint_subscriptions.dart` gain
  `sub_err_busy`, `sub_err_storage`, `sub_err_invalid_request`,
  `sub_err_probe_unavailable` and `sub_err_result_unknown`;
  `subscriptionErrorLabel` in `apps/gate_gui/lib/core/app_strings.dart` maps
  `SUBSCRIPTION_BUSY`, `SUBSCRIPTION_STORAGE_UNAVAILABLE`,
  `SUBSCRIPTION_INVALID_REQUEST`, `SUBSCRIPTION_PROBE_UNAVAILABLE` and
  `SUBSCRIPTION_RESULT_UNKNOWN` to those five keys. The Flutter test
  `apps/gate_gui/test/user_facing_errors_test.dart` ("subscription failures
  name a busy store, a failed save and an unconfirmed result") pins the five
  labels against `sub_err_unavailable` in every locale, and the new guard
  `tool/tests/test_gate_subscription_copy.py` (workflow step "Subscription
  failure copy") pins the copy, the switch arms, the Android/Dart emitters and
  the Flutter assertions. Local guards 30 tests OK; `check_l10n_parity.py`
  reports parity OK.
- Release: commits `a56ac0d` (fix), `fbd8588` (version 1.0.69). Verify run
  50446133326 passed. Full build 50446470726 passed all four jobs (Regression
  checks, Android arm64-v8a, Windows x64, Collect artefacts). Artifacts: zip
  30,000,857 B
  `14e2ba0175b4e83284587b2f0cc42e45539dc4e98a210d86a6d78d0ef2d39dcd`,
  apk 20,951,360 B
  `30b1073d85cbe40ac139d3f8ad76a47042278065f311e6065da21fdda30ddd92`,
  setup 21,348,488 B
  `8b94905a39b1465e4f59ff66e698bceb20413f6497479ad1a4b4caf345a32004`,
  latest.json 792 B
  `317bbc29feb4e22620c350048eee33cb3d7acf00f14e701ce958f9dca90650f8`,
  notes 3,386 B
  `f60327745ebc70ebf0f9669bf9e9e25fa0eb87735ecb04fa1b48e6299d310b14`.
  APK certificate `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`
  (`C=CN,O=Gate,CN=Gate Release`). GitHub release 488806693 (v1.0.69) in
  skykov/gate-dist. Deployed from `/tmp/gate-final-50446470726` with backup
  `/srv/gate-backups/gate-1.0.69-before-50446470726`. Public read-back
  (`_release/gate-1.0.69/public-verification.txt`, 22,834 B, 244 lines):
  manifest 1.0.69 with 2 artifacts, zip and apk HTTP 200 with server-side sha
  matched the host, notes `/notes/1.0.69/` 3,386 B, pool 200 (528 servers,
  commit `6506d90db499be9e5b8e60994ad82e1e9561da83`, generated
  2026-12-19T05:41:19.513Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Older releases stayed valid through 1.0.68, 1.0.67, 1.0.66, 1.0.65,
  1.0.64, 1.0.63, 1.0.62, 1.0.61, 1.0.60, 1.0.59, 1.0.58, 1.0.57, 1.0.56,
  1.0.55, 1.0.54, 1.0.53, 1.0.52, 1.0.51, 1.0.50, 1.0.49, 1.0.48, 1.0.47,
  1.0.46, 1.0.45, 1.0.36 and 1.0.10 (all HTTP 200); backups kept for
  1.0.58..1.0.69.

## 1.0.68 - Android diagnostics export failures name their cause

- Goal round (2026-12-19, fourth round): the Android diagnostics coordinator
  sends `DIAGNOSTICS_SESSION_MISMATCH` (plural) for an expired diagnostic
  session, while the catalogue entry is singular
  (`DIAGNOSTIC_SESSION_MISMATCH`); `DIAGNOSTICS_DESTINATION_FAILED` (the
  document picker returned no destination or could not be opened) and
  `DIAGNOSTICS_IN_PROGRESS` (another export is already waiting for a
  destination) had no `diag_fail_*` entry at all. All three reached the
  diagnostics banner as the generic "Operation failed" instead of the
  localized title and remedy.
- Fix: `apps/gate_gui/lib/core/engine_code_aliases.dart` maps
  `DIAGNOSTICS_SESSION_MISMATCH` onto `DIAGNOSTIC_SESSION_MISMATCH`; all 21
  locale files gain `diag_fail_DIAGNOSTICS_DESTINATION_FAILED` and
  `diag_fail_DIAGNOSTICS_IN_PROGRESS`;
  `apps/gate_gui/lib/core/user_facing_errors.dart` adds
  `DIAGNOSTICS_DESTINATION_FAILED` to the `diag_fix_export_bundle` arm and
  `DIAGNOSTICS_IN_PROGRESS` to `diag_fix_retry`. The Flutter tests
  (`apps/gate_gui/test/user_facing_errors_test.dart`,
  `apps/gate_gui/test/audit_platform_feedback_test.dart`) pin the exact
  localized text for all three codes, and the new guard
  `tool/tests/test_gate_diagnostics_copy.py` (workflow step "Diagnostics
  export copy") pins the copy in every locale, the remediation arms, the
  Android spellings and the Flutter assertions. Local guards 45 tests OK.
- Release: commits `1769b39` (fix), `62e3fe1` (version 1.0.68). Verify run
  50439646636 passed. Full build 50440049423 passed all four jobs (Regression
  checks, Android arm64-v8a, Windows x64, Collect artefacts). Artifacts: zip
  29,992,953 B
  `f0979b6f6111abdbf09a2563af8f424ecf85b61a09545d29e9906c14cd7911e2`,
  apk 20,943,808 B
  `e099c643bfdd6fd12606d5b710048259cd250f17ce6503bb87d9c0271173514a`,
  setup 21,346,203 B
  `dd32e9922338e083de8c7251837bcfb3f4c11800b1b633d64a8f2f70ff62d97f`,
  latest.json 792 B
  `c6b77573610f785f739e4331378879f9a2629e64238e724a058a464e6a0555d7`,
  notes 3,386 B
  `7477cd54224533cb0e3df6290a8b536b2eb75fa59d8f9eb5f8d4ddca27976d6e`.
  APK certificate `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`
  (`C=CN,O=Gate,CN=Gate Release`). GitHub release 488769404 (v1.0.68) in
  skykov/gate-dist. Deployed from `/tmp/gate-final-50440049423` with backup
  `/srv/gate-backups/gate-1.0.68-before-50440049423`. Public read-back
  (`_release/gate-1.0.68/public-verification.txt`, 10,866 B, 230 lines):
  manifest 1.0.68 with 2 artifacts, zip and apk HTTP 200 with server-side sha
  matched the host, notes `/notes/1.0.68/` 3,386 B, pool 200 (549 servers,
  commit `e1faafd30b6a997930d7afe9674441ccc2db4444`, generated
  2026-12-19T04:30:35.322Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Older releases stayed valid through 1.0.67, 1.0.66, 1.0.65, 1.0.64,
  1.0.63, 1.0.62, 1.0.61, 1.0.60, 1.0.59, 1.0.58, 1.0.57, 1.0.56, 1.0.55,
  1.0.54, 1.0.53, 1.0.52, 1.0.51, 1.0.50, 1.0.46, 1.0.45, 1.0.36 and 1.0.10
  (all HTTP 200); backups kept for 1.0.58..1.0.68.

## 1.0.67 - an Android backup can be sealed with a password

- Goal round (2026-12-19, third round): an Android backup is a plain JSON file
  holding every profile, policy file and protected identity, so a copy kept in
  cloud storage or on a shared drive was readable by anyone. Export now offers
  an optional password: a backup saved with one is sealed with
  PBKDF2-HMAC-SHA256 (210,000 iterations, 16-byte salt) and AES-256-GCM
  (12-byte IV, AAD `gate-backup-encrypted|1|pbkdf2-hmac-sha256|<iterations>`)
  into a `gate-backup-encrypted` v1 envelope
  (`apps/gate_gui/android/app/src/main/kotlin/xyz/gate/vpn/BackupCipher.kt`).
  Passwords must be 8-128 characters; the plain archive buffer is zeroed
  after sealing (`AndroidBackup.export` rejects a weak password before the
  save dialog opens). A backup saved without a password keeps the 1.0.63
  format, so older builds still read it.
- Importing a sealed file asks for its password without picking the file
  again: `MainActivity.finishBackupImport` keeps the picked bytes in
  `pendingEncryptedBackup` and answers `BACKUP_PASSWORD_REQUIRED`;
  `pickBackupOrUnlock` retries the staged password against those bytes. A
  wrong password answers `BACKUP_PASSWORD_WRONG` and keeps the dialog open;
  cancelling drops the picked file through `discardBackup`. Dart mirrors this
  with `BackupClient.exportBackup({String? password})` and
  `BackupClient.importBackup({String? password})`, an export password dialog
  and an unlock dialog in `apps/gate_gui/lib/screens/backup_screen.dart`.
  Three new codes (`BACKUP_PASSWORD_REQUIRED`, `BACKUP_PASSWORD_WRONG`,
  `BACKUP_PASSWORD_WEAK`) have `diag_fail_*` copy, remediation keys and
  translations in all 21 locales.
- Tests: five new JVM tests in `AndroidBackupTest.kt` (round trip, wrong
  password, missing password, KDF header authentication, unknown cipher,
  short password, length bounds); four Flutter widget tests in
  `apps/gate_gui/test/backup_test.dart`; guard
  `tool/tests/test_gate_android_backup.py` pins the cipher constants, the
  channel flow and the copy. Local guards 30 tests OK.
- Release: commits `083b4be` (feature), `db7eb7a` (version 1.0.67). Verify run
  50427674607 passed. Full build 50428334706 passed all four jobs (Regression
  2m24s, Android arm64-v8a 8m37s, Windows x64 32m17s, Collect 14s). Artifacts: zip
  29,989,219 B
  `7dadfb65bb37cccfe24477babee97fc361392fda27811cb8d5457f13e29b3d3d`,
  apk 20,939,508 B
  `41964fed5a578845751d7ec0a972da92708def7cf376b14951845eda707c50d1`,
  setup 21,344,516 B
  `4e8424b9a557acfee303c67fa7fd3369bc1825771002375600a18576265d9cd6`,
  latest.json 792 B
  `f9265704a85a575a7b15a5ce8995377df6c88fd0e9b298c9c8cabe866ef07b7c`,
  notes 3,386 B
  `a69e2956243607245622647d054fa133c6a96b6d0a61daddd9e8627afee5591a`.
  APK certificate `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`
  (`C=CN,O=Gate,CN=Gate Release`). GitHub release 488707158 (v1.0.67) in
  skykov/gate-dist. Deployed from `/tmp/gate-final-50428334706` with backup
  `/srv/gate-backups/gate-1.0.67-before-50428334706`. Public read-back
  (`_release/gate-1.0.67/public-verification.txt`, 10,313 B, 216 lines):
  manifest 1.0.67 with 2 artifacts, zip and apk HTTP 200 with server-side sha
  matched the host, notes `/notes/1.0.67/` 3,386 B, pool 200 (565 servers,
  commit `1af5dc4233243af874599dd3779e1719c2c9d29c`, generated
  2026-12-19T02:40:58.326Z), `/geo/cn.dat` 238,553 B, gate-dist.service
  active. Older releases stayed valid through 1.0.66, 1.0.65, 1.0.64, 1.0.63,
  1.0.62, 1.0.61, 1.0.60, 1.0.59, 1.0.58, 1.0.57, 1.0.56, 1.0.55, 1.0.54,
  1.0.53, 1.0.52, 1.0.51, 1.0.50, 1.0.46, 1.0.45, 1.0.36 and 1.0.10 (all HTTP
  200); backups kept for 1.0.58..1.0.67.

## 1.0.66 - a successful restore reports on the next start and the Android tests resolve Flutter artefacts

- Goal round (2026-12-19): after a backup restore Gate restarts, so the screen
  that started the restore is gone before it can say whether the restore
  worked. `AppController.initialize` now calls `_consumeBackupRestoreResult()`
  once (`apps/gate_gui/lib/state/app_controller.dart`), which reads the stored
  outcome through `takeBackupRestoreResult()` and turns it into the Home
  notice (`backup_restored`) or error (`backup_restore_failed`).
  `restoreAppBackup` drops a stored failed outcome after reporting it so the
  next start does not raise it twice. Tests in
  `apps/gate_gui/test/backup_test.dart` pin both paths; guard
  `tool/tests/test_gate_android_backup.py` pins the controller hook.
- Build fix: the new Android unit tests (`AndroidUpdateCheckTest`,
  `AndroidBackupTest`) resolved Flutter engine debug artefacts
  (`io.flutter:armeabi_v7a_debug:1.0.0-69c8c61792f04cc809dfef0c910414fb9afc06cd`)
  from Maven Central, which answered HTTP 429. Android settings now ask
  `https://storage.googleapis.com/download.flutter.io` before the Maven mirror
  (`apps/gate_gui/android/build.gradle.kts`); guard
  `tool/tests/test_gate_android_repositories.py` checks the order.
- Release: commits `6cdfb53` (fix), `ff2f773` (version 1.0.66), `25bbe89`
  (build fix). Verify run 50410743209 passed before the bump. Full build
  50415318018 passed all four jobs (Android 12m, Windows 21m, Regression 2m,
  Collect). The earlier build 50411651675 was cancelled after the Android
  unit test step failed on the Maven 429.
  Artifacts: zip 29,975,330 B
  `4761016b64ec6664497fcd469c221405846f8cad6f78969946eb65753f40e855`,
  apk 20,922,684 B
  `a9b3c45a872a9314d81521debc7e108a219fe9edbe25b958bf2df7e0ce19093e`,
  setup 21,334,183 B
  `b6af75466633aedde6f2020463215281a20ca012b23996c596d23de7099d18e3`,
  latest.json 792 B
  `8f62a6a8856cd0c16339dbed6b2a86ce3574b45b380f0807589b6b85c85c9a52`,
  notes 3,386 B
  `2251dd6a88364e81195e011c635c75c3969f5d3691cbe3d4cdb3312bbbf4742d`.
  APK certificate `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`
  (`C=CN,O=Gate,CN=Gate Release`). GitHub release 488639136 (v1.0.66) in
  skykov/gate-dist. Deployed from `/tmp/gate-final-50415318018` with backup
  `/srv/gate-backups/gate-1.0.66-before-50415318018`. Public read-back
  (`_release/gate-1.0.66/public-verification.txt`, 19,462 B): manifest 1.0.66
  with 2 artifacts, zip and apk HTTP 200 with server-side sha matched the
  host, notes `/notes/1.0.66/` 3,386 B, pool 200 (566 servers, commit
  `024dc613948f08846a8bb9d09106642735332e1c`, generated
  2026-12-19T00:40:48.210Z), `/geo/cn.dat` 238,553 B, gate-dist.service active.
  Older releases stayed valid through 1.0.65, 1.0.64, 1.0.63, 1.0.62, 1.0.61,
  1.0.60, 1.0.59, 1.0.58, 1.0.57, 1.0.56, 1.0.55, 1.0.54, 1.0.53, 1.0.52,
  1.0.51, 1.0.50, 1.0.46, 1.0.45, 1.0.36 and 1.0.10 (all HTTP 200); backups
  kept for 1.0.58..1.0.66.

## 1.0.65 - device storage failures name the data instead of Operation failed

- Goal round (2026-12-19): audit every error code the Dart UI and the Android
  shell can show and report.
  - Audit scripts `_tmp/audit_unhandled.py`, `_tmp/en_keys.py`: Dart 80 codes
    with 36 that had no catalogue entry or alias; Kotlin 61 codes with 32
    unhandled. Most are internal (SUBSCRIPTION_* and SCENARIO_* already route
    through `subscriptionErrorLabel` / `scenarioErrorKey`; CHAIN_IMPORT_UNCERTAIN
    is caught in `chain_batch_import.dart`), so this round closed the device
    storage family that users actually hit.
- Copy added in all 21 locale catalogues (`apps/gate_gui/lib/core/l10n/*.dart`)
  for six engine names:
  `diag_fail_CLEAR_ALL_FAILED` ('Gate could not clear all local data'),
  `diag_fail_LOCAL_PREFERENCES_FAILED` ('Gate could not save this setting on
  this device'), `diag_fail_PROFILE_STORE_FAILED` ('Gate could not save or load
  the account list'), `diag_fail_PER_APP_STORE_FAILED` ('Gate could not save
  the per-app proxy rules'), `diag_fail_PER_APP_CATALOG_FAILED` ('Gate could
  not list the apps installed on this device'), `diag_fail_CHAIN_FILE_READ_FAILED`
  ('Gate could not read that chain profile file').
- `apps/gate_gui/lib/core/user_facing_errors.dart` remediation:
  CLEAR_ALL_FAILED and PER_APP_CATALOG_FAILED -> `diag_fix_retry`;
  LOCAL_PREFERENCES_FAILED, PROFILE_STORE_FAILED, PER_APP_STORE_FAILED ->
  `diag_fix_check_app_data`; CHAIN_FILE_READ_FAILED -> `diag_fix_choose_chain_file`.
- `apps/gate_gui/lib/core/engine_code_aliases.dart` maps four Android shell
  spellings onto names that already have copy: `RECENTS_SETTINGS_FAILED` and
  `PLATFORM_LOCALE_SAVE_FAILED` -> `LOCAL_PREFERENCES_FAILED`,
  `ENGINE_IPC_CLOSED` -> `ENGINE_IPC_UNAVAILABLE`, `ENGINE_IPC_TIMEOUT` ->
  `ENGINE_REQUEST_TIMEOUT`.
- Tests: `apps/gate_gui/test/user_facing_errors_test.dart` adds 'device storage
  failures name the data that could not be saved'; guard
  `tool/tests/test_gate_storage_failures.py` asserts every one of the 21
  catalogues carries each `diag_fail_*` key with copy, each remediation arm is
  present, the aliases and the Android spellings they map exist, and the Flutter
  test pins them. A workflow step "Storage failure copy" runs it in Regression
  checks (needed by `test_gate_ci_covers_every_guard`). Local guards: 23 tests
  OK across the seven guard modules touched.
- Release: commits `7d5aa56` (fix), `a9ef2f9` (version 1.0.65). Verify run
  50397531051 (Regression 2m23s) passed before the bump. Full build
  50398377934 passed all four jobs (Android 12m14s, Windows 21m11s, Regression
  2m16s, Collect 10s).
  Artifacts: zip 29,974,718 B
  `caf138e8ac57c21b77c34394798ecc0acf1f22148b4a476e0613ebeccedf0ce3`,
  apk 20,922,408 B
  `f3adec06181f86d183ccba46fd6fff05a33216a11ec871184558b1efb59bcd1b`,
  setup 21,333,225 B
  `cf8b325ccb729d26e6fdf409c852c6a5b62d02c3a585e7ce80a3a6075da6d24d`,
  latest.json 792 B
  `b65504ec9310e73ceb458444fa3a5df2b7c4ce57071aa880030b28fb6a719141`,
  notes 3,386 B
  `6539767f0fe6e3e485ddd04caf0b6d86879668965048a39d29bbe6be78e650cd`.
  GitHub release 488551051 (v1.0.65) in skykov/gate-dist. Deployed from
  `/tmp/gate-final-50398377934` with backup
  `/srv/gate-backups/gate-1.0.65-before-50398377934`. Public read-back:
  manifest 1.0.65 with 2 artifacts listing the GitHub release URLs, zip and apk
  HTTP 200 with server-side sha matched the host, 792 B no-store manifest,
  notes `/notes/1.0.65/` 3,386 B, pool 200 (503 servers, commit
  `034bda355f284c85551e0e8cb602320a2aa8e384`, generated
  2026-12-18T22:40:58.597Z), `/geo/cn.dat` 238,553 B, gate-dist.service active.
  Older releases stayed valid through 1.0.64, 1.0.63, 1.0.62, 1.0.61, 1.0.60,
  1.0.59, 1.0.58, 1.0.57, 1.0.56, 1.0.55, 1.0.54, 1.0.53, 1.0.52, 1.0.51,
  1.0.50, 1.0.45, 1.0.36 and 1.0.10 (all HTTP 200); backups kept for
  1.0.58..1.0.65.

## 1.0.64 - a cancelled Android restore never runs and geo cache stays out of backups

- Found while re-reading the 1.0.63 Android backup code the same night it
  shipped; no report from the owner. Two defects:
  1. `importBackup` staged the picked file as `backup-restore-pending.json`
     before the Dart confirmation dialog. Cancelling (or dismissing) the
     dialog left that file in place; on the next cold start
     `applyPendingRestoreOnce` would wipe and replace every account without
     the user confirming. Fix: `AndroidBackup.STAGED_FILE`
     (`backup-restore-staged.json`) is only a validated copy. Startup drops
     any stale staged file and only ever applies `PENDING_FILE`
     (`backup-restore-pending.json`) left by a confirmed restore.
     `restoreNow` promotes staged to pending (atomic rename, so a crash
     during restore is resumed from the same bytes). Channel `discardBackup`
     plus `BackupClient.discardBackup()` and
     `AppController.discardAppBackup()`; the screen calls it when the
     confirmation is declined and when the restore call fails. Dart test
     `apps/gate_gui/test/backup_test.dart` asserts `discardCalls == 1` after
     cancelling.
  2. `noBackupFilesDir/gate_config/geo/` holds downloaded geo databases
     (`geoip.dat` 23 MB, `dlc.dat` 2.4 MB, `cn.dat` 238 KB). The recursive
     config read hit the 8 MB per-file limit, so any device that ever
     downloaded geo rules could not export a backup (and a 24 MB archive
     limit would also be exceeded). Fix:
     `BackupFiles.CACHE_TOP_DIRECTORIES = setOf("geo")`;
     `readDirectory(..., skipTopDirectories = ...)` skips the top-level
     `geo` folder on export, and `replaceDirectory(..., keepTopDirectories
     = ...)` keeps it on restore. `restoreSnapshot` now reads only
     `profiles-v2.json` to find old profile ids (`previousProfileIds`)
     instead of loading the whole config folder. Kotlin unit test
     `AndroidBackupTest.downloadedGeoDatabasesStayOutOfTheBackupAndSurviveARestore`.
- Guard `tool/tests/test_gate_android_backup.py` asserts the staged/pending
  split, that startup discards staged before considering pending, that only
  `restoreNow` promotes staged, the `discardBackup` channel/Dart surface and
  the `geo` cache exclusion. Local guards: 37 tests OK; verify run
  50379495124 success. First full build 50380176940 failed in the Android
  job because the new test called `geoFile.parentFile.mkdirs()`; fixed in
  `f894691` (`?.mkdirs()`) and the second build 50385293605 passed all four
  jobs (Android unit tests green).
- Release: commits `7525275`, `f894691`, `2ae9ed5` (version 1.0.64);
  artifacts zip 29,968,529 B
  `cf22927ae5c250383e693e4473c6af97795b939aba587702435cf1f327959760`,
  apk 20,919,844 B
  `48972794369a5fe05160f565d620827d3805cf27d26958ff5fc6b6d23440b939`,
  setup 21,332,275 B
  `0092cf360d20ef4b7ce30c56ef7fdbe5e7c11d8abcfaf3b88add3d589380bebc`,
  latest.json 792 B
  `785703288a179d0f1ed84bdd782f0093405428fd7517a0c26ccfce205f816672`,
  notes 3,386 B
  `fcbf79c9ae9c784f48b347454d765deca6de255f6b6067562f5f071b00e777ea`.
  GitHub release 488484447 (v1.0.64) in skykov/gate-dist.
  Deployed from `/tmp/gate-final-50385293605` with backup
  `/srv/gate-backups/gate-1.0.64-before-50385293605`. Public read-back:
  manifest 1.0.64 with 2 artifacts listing the GitHub release URLs, zip and
  apk HTTP 200 with server-side sha matched the host, 792 B no-store
  manifest, notes `/notes/1.0.64/` 3,386 B, pool 200 (511 servers, commit
  `543446e96087efe14a43f4cc974d6dba4d5dfcdf`, generated
  2026-12-18T21:30:52Z), `/geo/cn.dat` 238,553 B, gate-dist.service active.
  Older releases stayed valid through 1.0.63, 1.0.62, 1.0.61, 1.0.60, 1.0.59,
  1.0.58, 1.0.57, 1.0.56, 1.0.55, 1.0.54, 1.0.53, 1.0.52, 1.0.51, 1.0.50,
  1.0.45, 1.0.36 and 1.0.10 (all HTTP 200); backups kept for 1.0.58..1.0.64.
- Note: a first deploy attempt used a stage script still pointing at the
  cancelled run folder 50380176940; it stopped before touching /srv/gate-dist
  and left an incomplete backup directory that was removed by hand before the
  correct deploy. No published file was changed by the failed attempt.

## 1.0.63 - back up and restore every Android account, scene and setting

- Request (2026-12-18): "一定做好优化，我提出的意见，要看到结果" after the
  1.0.62 signing transition still asked Android users for one last uninstall;
  the owner wanted app data to survive reinstalls and phone changes.
- Feature: Settings > Backup & restore (Android only, shown when the engine
  implements `BackupClient`) exports one JSON file through the system file
  picker and restores it through the system document picker.
  - `apps/gate_gui/android/app/src/main/kotlin/xyz/gate/vpn/AndroidBackup.kt`
    (530 lines): `BackupArchiveCodec` writes format `gate-backup` version 1
    with `config` (`noBackupFilesDir/gate_config`, including
    `profiles-v2.json` with profiles, scenarios, scenario selection and
    subscriptions), `policy` (`filesDir/policy-v2`), `identities` (every
    `SecureIdentityStore.Record` per profile, from
    `noBackupFilesDir/gate_identity_v1`, encrypted at rest by Android
    KeyStore), and the two preferences files `FlutterSharedPreferences` and
    `gate_identity_v1`. Logs, IPC handoff files, update state and permission
    flags stay out. Limits: 24 MB archive, 8 MB per file, 16 MB per folder,
    128 KB per identity value; paths, profile ids and record keys are
    validated on decode; `profiles-v2.json` must be present.
  - `AndroidBackup.stageRestore` only validates and writes
    `filesDir/backup-restore-pending.json`; `MainActivity` then offers
    "Restart now", which schedules an `AlarmManager` relaunch of
    `MainActivity` (NEW_TASK|CLEAR_TASK, 600 ms) and exits the process;
    `applyPendingRestoreOnce` runs at the start of `onCreate` before
    `ensureEngineComponents()` and `super.onCreate`: preferences are cleared
    and rewritten, both folders replaced atomically, identities re-encrypted
    through `SecureIdentityStore.put`, identities absent from the backup
    deleted, then the pending file is removed and the outcome recorded in
    `gate_backup_state`. A failed apply still removes the pending file so
    the app cannot loop.
  - `MainActivity.kt` adds channel methods `exportBackup`, `importBackup`
    (requires `confirmed: true`, otherwise `CONFIRMATION_REQUIRED`) and
    `restartForRestore`, plus `CreateDocument("application/json")` and
    `OpenDocument` launchers; errors `BACKUP_IN_PROGRESS`,
    `BACKUP_EXPORT_FAILED`, `BACKUP_IMPORT_FAILED`, `BACKUP_FILE_INVALID`,
    `BACKUP_RESTORE_MISSING`. Writes run on `identityExecutor`, the document
    bytes are zeroed after use.
  - `apps/gate_gui/lib/services/engine_client.dart`: new optional
    `BackupClient` interface implemented by `MethodChannelEngineClient` only,
    so other platforms and `FakeEngineClient` stay untouched.
  - `apps/gate_gui/lib/state/app_controller.dart`: `backupSupported`,
    `exportBackup()`, `importBackup(confirmed: ...)` (refuses while the VPN
    is not disconnected with `backup_disconnect_first`) and
    `restartForBackupRestore()`.
  - `apps/gate_gui/lib/screens/backup_screen.dart` (227 lines) and the
    `settings-backup` row in `settings_screen.dart`: export confirmation
    warns the file holds account secrets; import confirmation warns that the
    current data will be replaced; after a successful export a snackbar
    shows `backup_exported`; after staging, a dialog says a restart is
    needed with a "Restart now" button.
  - All 21 l10n catalogs gained the same 18 UI keys (`backup_*`) and the error
    catalog gained `diag_fail_BACKUP_*` codes and the remediation keys
    `diag_fix_backup_storage` and `diag_fix_choose_backup`
    (`user_facing_errors.dart`).
- Tests and guards: new Flutter `apps/gate_gui/test/backup_test.dart`
  (export/import/restart flows, disconnect-first refusal, settings entry on
  Android), new Kotlin `apps/gate_gui/android/app/src/test/kotlin/xyz/gate/vpn/AndroidBackupTest.kt`
  (8 tests: archive round trip, non-backup JSON, future version, path
  traversal, invalid profile id, unknown identity record, missing
  profiles-v2.json, folder replacement with nested paths), new Python guard
  `tool/tests/test_gate_android_backup.py` pinning the channel contract,
  l10n keys and that the Android job runs both Kotlin test classes
  (`AndroidUpdateCheckTest` and `AndroidBackupTest`) with
  `-x buildRustAndroidDebug` and `GATE_ANDROID_ABI=arm64-v8a`. CI run
  50305656374 failed on `putDouble` (SharedPreferences has no such method);
  commit `c1d1587` switched float preferences to `putFloat` and added the
  Kotlin codec tests; the Android job then passed in build run 50308327036.
- Release evidence (2026-12-18): commits `eebb64d` (feature), `adc3ffd` and
  `0b6dc83` (Dart type fixes found by `flutter analyze`), `0b2b04a` (bump
  1.0.63, pubspec `1.0.63+63`), `c1d1587` (float prefs + Kotlin tests).
  Build run `50308327036` green on all four jobs (Regression checks incl. 233
  Flutter tests and analyze; Android incl. `AndroidUpdateCheckTest` and
  `AndroidBackupTest`; Windows; Collect artefacts). `gate_verify_release.py`
  passed with 0 failures; APK certificate still pinned to
  `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`.
  GitHub release id `488010248`
  (https://github.com/skykov/gate-dist/releases/tag/v1.0.63) holds five
  assets. Packages: `Gate-1.0.63-windows-x64.zip` 29,969,074 B sha256
  `7ddd1182db3eb077dee6626f61045e76cb9c03c46260b16937cee5931cc5aa20`,
  `gate-1.0.63-android-arm64-v8a.apk` 20,919,412 B sha256
  `b5fe03af66c1e80bcc37cea3bf47dbeaae2daacc03a14dd19aee874e8ed16f4a`,
  `Gate-Setup-1.0.63-x64.exe` 21,330,113 B sha256
  `2c21ae166b412bbb44cb6df9574584b32d654c1088fb89c5e78914780a01c31e`,
  `latest.json` 792 B sha256
  `20ec13d0b19e52ca9d8326c8c27eb84cd3bca65c6fcff8f6ca805da373be3e0d`,
  `notes-1.0.63.html` 3,386 B sha256
  `0251a817163938ec97641dfe6ba8058637c48670e7ca7b3ee4f92083a8d89e4e`.
  Deployed from `/tmp/gate-final-50308327036` with backup
  `/srv/gate-backups/gate-1.0.63-before-50308327036`. Public read-back:
  manifest 1.0.63 with 2 artifacts listing the GitHub release URLs, zip and
  apk HTTP 200 with server-side sha matched the host, 792 B no-store
  manifest, notes `/notes/1.0.63/` 3,386 B, pool 200 (448 servers, commit
  `c2859eb334159d3949484324bb7a4b5947ec1331`, generated
  2026-12-18T14:30:40Z), `/geo/cn.dat` 238,553 B, gate-dist.service active.
  Older releases stayed valid through 1.0.62, 1.0.61, 1.0.60, 1.0.59, 1.0.58,
  1.0.57, 1.0.56, 1.0.55, 1.0.54, 1.0.53, 1.0.52, 1.0.51, 1.0.50, 1.0.45,
  1.0.36 and 1.0.10 (all HTTP 200); backups kept for 1.0.58..1.0.63.

## 1.0.62 - one permanent Android signing key and one download host policy

- Symptom (two reports on 2026-12-18): Android "Check for updates" still
  failed with "检查更新失败。请重试。" after 1.0.61; and installing 1.0.61 over
  1.0.58 required uninstalling first, which wiped the local profiles - every
  earlier Android release had the same problem.
- Root causes: (1) `AndroidMaintenance.parseUpdateResult` kept its own
  download-host allowlist, which drifted away from the GitHub release mirror
  manifest; 1.0.61 only added the second URL and left two allowlists in place.
  (2) `.github/workflows/gate-build.yml` ran `keytool -genkeypair` for every
  build when the `GATE_KEYSTORE_BASE64` secret was missing, so each APK
  carried a fresh certificate and Android refused in-place updates. Measured
  certificate SHA-256 of 1.0.55..1.0.61: `150f8008...`, `20421fea...`,
  `62ca8063...`, `55f47a9b...`, `ec9731df...`, `a49bf850...`, `404b2b8a...` -
  seven releases, seven keys (all `CN=Gate CI Build,O=Gate,C=XX`).
- Fixes: commit `b7b94e5` removed the host allowlist from
  `AndroidMaintenance.parseUpdateResult`; it now requires only an https URL
  whose path ends with the versioned APK name, while the download-host policy
  lives only in `apps/gate_gui/lib/services/update_downloader.dart` (covered
  by `test/update_downloader_test.dart`). `tool/tests/test_gate_update_proxy_bypass.py`
  pins that division and the Android job runs `:app:testDebugUnitTest` for
  `AndroidUpdateCheckTest` with `GATE_ANDROID_ABI=arm64-v8a` and
  `-x buildRustAndroidDebug` (commit `d456f55`). Commit `bccaffa` stores a
  permanent PKCS12 release keystore in the repository secrets
  `GATE_KEYSTORE_BASE64`, `GATE_KEYSTORE_PASSWORD`, `GATE_KEY_ALIAS`
  (`gate-release`; local copy `D:\DSH_Desktop_Work\_keys\gate-android-release.p12`,
  never committed), removes the throwaway-key fallback so the workflow fails
  closed without those secrets, pins the certificate SHA-256
  `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`
  (subject `C=CN,O=Gate,CN=Gate Release`) in `tool/gate_verify_release.py`, and
  adds the guard `tool/tests/test_gate_android_signing.py` to the Regression
  checks job.
- Transition: the private keys of every APK before 1.0.62 were discarded with
  the runner, so moving from 1.0.61 (or earlier) to 1.0.62 still requires one
  last uninstall. From 1.0.62 on every release shares this certificate and
  installs over the previous one, keeping app data.
- Release evidence (2026-12-18): commits `b7b94e5` (fix), `b5d2d7d` (bump
  1.0.62, pubspec `1.0.62+62`), `bccaffa` (signing), `d456f55` (CI). Cancelled
  run `50264996877` (old throwaway-key build); failed run `50269072594`
  (Gradle test tried to rebuild Rust for every ABI); build run `50272256721`
  success on all four jobs (Regression checks incl. the signing guard,
  Android incl. the Kotlin update test, Windows, Collect artefacts).
  `gate_verify_release.py` failures 0; APK certificate `d2606caf...` matches
  the pin. GitHub release id `487727853`
  (https://github.com/skykov/gate-dist/releases/tag/v1.0.62) holds five assets.
  Packages: `Gate-1.0.62-windows-x64.zip` 29,949,653 B sha256
  `3b46ea7949046480849306530adbb8b8995d93bcf41d6ebb9580aec534443f01`,
  `gate-1.0.62-android-arm64-v8a.apk` 20,887,916 B sha256
  `08b3a3276a9a1aa8461b8d3f0a159b76e9c43aa6795b5475b8aaf870558180f8`,
  `Gate-Setup-1.0.62-x64.exe` 21,318,375 B sha256
  `fc7eace76524e5c4ec0d1b9b462d3011ffb8b89073ad53664d5bd051c56a43b8`,
  `latest.json` 792 B sha256
  `2be1465203d82e7e85b56b7514650d3fd07707a556415a2a86a00c39cf9e4aca`,
  `notes-1.0.62.html` 3,386 B sha256
  `e1dc45e27087578f0b1e7c4604dd7444518a2e4538d5cb663573777116e21533`.
  Deployed from `/tmp/gate-final-50272256721` with backup
  `/srv/gate-backups/gate-1.0.62-before-50272256721`. Public read-back:
  manifest 1.0.62 with 2 artifacts listing the GitHub release URLs, zip and
  apk HTTP 200 with server-side sha matched the host, 792 B no-store manifest,
  notes `/notes/1.0.62/` 3,386 B, pool 200 (490 servers, commit
  `74a67b9484bcd676efdb3d63f5934e541aa55243`, generated
  2026-12-18T10:41:11Z), `/geo/cn.dat` 238,553 B, gate-dist.service active.
  Older releases stayed valid through 1.0.61, 1.0.60, 1.0.59, 1.0.58, 1.0.57,
  1.0.56, 1.0.55, 1.0.54, 1.0.53, 1.0.52, 1.0.51, 1.0.50, 1.0.45, 1.0.36 and
  1.0.10 (all HTTP 200); backups kept for 1.0.58..1.0.62.

## 1.0.61 - the Android update check accepts the release mirror URL

- Symptom: on Android 1.0.58, "Check for updates" always failed with
  "检查更新失败。请重试。" (`update_check_failed`, code `UPDATE_CHECK_FAILED`),
  so the phone could not move to 1.0.59/1.0.60. Windows was not affected.
- Root cause: the manifest written since commit `e6fc46f` (the GitHub
  release mirror) lists every package under
  `https://github.com/skykov/gate-dist/releases/download/v<version>/<name>`.
  `AndroidMaintenance.parseUpdateResult`
  (`apps/gate_gui/android/app/src/main/kotlin/xyz/gate/vpn/AndroidMaintenance.kt`)
  still required `download_url == "https://dl.903333.xyz/files/<name>"` (the
  self-hosted prefix) and threw
  `IOException("The Rust update checker returned an invalid Android package.")`.
  `updateCheckErrorCode` maps unknown failures to `UPDATE_CHECK_FAILED`, which
  the GUI shows as "检查更新失败。请重试。". The failure only appears when the
  server has a newer version (`available: true`); 1.0.58 therefore never saw
  a 1.0.59/1.0.60 package. The shared Dart downloader already accepts both
  hosts and falls back to `dl.903333.xyz/files/<name>`, so Windows (which
  downloads through Dart) was always fine.
- Fix: `AndroidMaintenance.kt` adds `RELEASE_MIRROR_PREFIX =
  "https://github.com/skykov/gate-dist/releases/download/"` and compares
  `download_url` against both `"$RELEASE_DOWNLOAD_PREFIX$name"` and
  `"$RELEASE_MIRROR_PREFIX" + "v$version/$name"` (`downloadUrl !in
  expectedUrls`).
- Guards: new Kotlin unit test
  `apps/gate_gui/android/app/src/test/kotlin/xyz/gate/vpn/AndroidUpdateCheckTest.kt`
  (mirror URL accepted, self-hosted URL accepted, current-version manifest,
  foreign host rejected, wrong-version mirror rejected); new CI guard class
  `AndroidUpdateManifestTest` in `tool/tests/test_gate_update_proxy_bypass.py`
  holds the Kotlin constant, the workflow's `--mirror-base` shape
  (`.../download/v${GATE_VERSION#v}`) and the both-URLs comparison together.

Release evidence (2026-12-18): commit `6f2ecc2` (fix), `9259ecc` (bump
1.0.61, pubspec `1.0.61+61`); verify run `50251675937` green (Regression
checks), build run `50252627449` success on all four jobs (Android job
compiled the changed Kotlin). GitHub release id `487602433`
(https://github.com/skykov/gate-dist/releases/tag/v1.0.61) holds five assets.
Packages: `Gate-1.0.61-windows-x64.zip` 29,950,684 B sha256
`1d598e0cfefeae4035f6a43b9f569f7856d23e3c46d111bd8115e5a40090b729`,
`gate-1.0.61-android-arm64-v8a.apk` 20,887,384 B sha256
`fe6fcb8be45e7aaef1bc60801a2ea7f8bd7eb7cc9a5367ecae3c101f30669839`,
`Gate-Setup-1.0.61-x64.exe` 21,320,699 B sha256
`f53157ed057135f8bc3ae4ed8dcc580e01ef34e46d4b7cfbda2dbe97f2d396d9`,
`latest.json` 792 B sha256
`0c0c0c928610a0be1a3ed2c7402af996fe2f7a27767f65cb7340af23d828668e`,
`notes-1.0.61.html` 3,386 B sha256
`1b06fdc283765d8daa1867290833542665037ccae91ec3a4bf83fc0e342ed050`.
Deployed from `/tmp/gate-final-50252627449` with backup
`/srv/gate-backups/gate-1.0.61-before-50252627449`. Public read-back: manifest
1.0.61 with 2 artifacts listing the GitHub release URLs, zip and apk HTTP 200
with server-side sha matched the host, 792 B no-store manifest, notes
`/notes/1.0.61/` 3,386 B, pool 200 (504 servers, commit `3527c2ac`,
generated 2026-12-18T08:50:48Z), `/geo/cn.dat` 238,553 B, gate-dist.service
active. Older releases stayed valid through 1.0.60, 1.0.59, 1.0.58, 1.0.57,
1.0.56, 1.0.55, 1.0.54, 1.0.53, 1.0.52, 1.0.51, 1.0.50, 1.0.45, 1.0.36 and
1.0.10 (all HTTP 200).
- Cleanup (user asked to delete old files on 2026-12-18): local `_artifacts`
  old run dirs (45 dirs, freed 3.1 GB) and `_release` 1.0.15-1.0.39 (24 dirs,
  freed 1.6 GB) were removed, leaving `_artifacts/50237586884` plus the
  current run and `_release/gate-1.0.40` through `gate-1.0.61`; VPS
  `/srv/gate-backups` was pruned from 28 backups (1.0.33-1.0.60, ~4.5 GB) to
  four (`gate-1.0.58-before-50217694288`, `-1.0.59-before-50228117892`,
  `-1.0.60-before-50237586884`, `-1.0.61-before-50252627449`) and old
  `/tmp/gate-final-*` stage dirs were removed; the origin host now has 32 GB
  free.
