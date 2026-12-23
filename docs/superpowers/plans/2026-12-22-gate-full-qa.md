# Gate Full QA Execution Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:executing-plans` for this plan; keep the existing dirty worktree intact. No commits or publication.

**Goal:** Build an evidence-based feature/platform test matrix for the current Gate worktree, run checks that are already executable without installing or downloading tools, and report verified results and gaps.
**Architecture:** First inventory product features and their existing test evidence; then record the exact worktree/tool environment and run available automated checks; finally publish a matrix and a result report that separates automated evidence from real-platform checks.
**Tech Stack:** Flutter/Dart 3.44.7, Rust 1.97.1, Python unittest, existing GitHub Actions definitions, Markdown.
**Spec:** `docs/superpowers/specs/2026-12-22-gate-full-qa-design.md`

## Global Constraints

- Test object is the current `gate-release` worktree; record exact HEAD and dirty status before running tests.
- Preserve all existing modified and untracked files; do not stage, revert, overwrite, or normalize unrelated changes.
- Do not install SDKs/dependencies or download packages; run Flutter/Rust only if their required tools and dependencies are already present.
- Mark every test `PASS`, `FAIL`, `NOT RUN`, or `BLOCKED`; never infer a pass from source or historical results.
- Do not change system networking, install services, use live credentials, clear real user data, publish, deploy, commit, or push.
- Report reproducible failures only; do not start fixes until a separate fix scope/design is approved.

## Review Focus

- **Empty or malformed input** → map each feature to an existing invalid/empty-input test; record `NOT COVERED` if no test exists.
- **Repeated or concurrent operations** → map to the existing lifecycle/generation tests and include the exact repeated-operation cases in the matrix.
- **Network interruption, timeout, or partial failure** → distinguish deterministic fakes from actual network recovery evidence.
- **Restart, exit, cleanup, and update overlap** → include lifecycle and data-preservation tests, with candidate-bound output only.
- **Platform permissions and OS-owned network state** → never claim real acceptance based on Flutter/Rust unit tests; mark device/VM evidence separately.

## File Structure

- Create `docs/qa/gate-functional-test-matrix.md` — feature, platform, existing test, required environment, coverage gap, and result-status index.
- Create `docs/qa/gate-test-results.md` — exact candidate/environment, commands, start time, exit codes, summaries, failure references, and all `NOT RUN`/`BLOCKED` reasons.
- Design remains in `docs/superpowers/specs/2026-12-22-gate-full-qa-design.md`; this plan owns execution order only.

---

### Task 1: Establish candidate and environment baseline

**Files:**
- Create: `docs/qa/gate-test-results.md`

**Interfaces:**
- Consumes: current Git worktree, available command runners, pinned toolchain statements in `CONTRIBUTING.md` and CI.
- Produces: an evidence header with branch, full HEAD, dirty paths summary, UTC/local timestamp, OS, and availability of `python`, `flutter`, `dart`, `cargo`, and `rustc`.

- [ ] **Step 1: Capture source state**

Run from `D:\DSH_Desktop_Work\gate-src`:
`git status --short --branch; git rev-parse HEAD`

Record output without staging or cleaning any file.

- [ ] **Step 2: Capture tool availability without installing anything**

Check command resolution for `python`, `flutter`, `dart`, `cargo`, and `rustc`; also record whether `apps/gate_gui/android/local.properties` exists. Do not search unrelated user directories and do not install a missing toolchain.

- [ ] **Step 3: Record the baseline**

Create `docs/qa/gate-test-results.md` with only observed environment/state facts and a results table whose unrun items are explicitly `NOT RUN`.

**Verification:** Re-read the report and compare each recorded path/version with command output; no expected result is inferred.

### Task 2: Map product features to existing executable coverage

**Files:**
- Create: `docs/qa/gate-functional-test-matrix.md`
- Read: `README.md`, `docs/README.md`, `CONTRIBUTING.md`, `apps/gate_gui/README.md`, `.github/workflows/ci.yml`, `.github/workflows/linux.yml`, `.github/workflows/gate-build.yml`, relevant `docs/*` subsystem contracts, existing Dart/Rust/Python tests.

**Interfaces:**
- Consumes: Task 1 candidate baseline and repository-declared feature/platform scope.
- Produces: a matrix where each row has `feature`, `platform`, `existing test/command`, `scenario`, `environment dependency`, `status`, and `evidence/gap`.

- [ ] **Step 1: Enumerate feature areas from current product docs**

Cover onboarding/identity; connection and recovery; transports; proxy chains including VPN Gate; DNS/routing/ads; endpoint subscriptions; scenarios/profiles/import-export; diagnostics/logging; updates; preferences/data reset; platform UI/accessibility/locales; installation/removal. Add an area only when current docs or code establish it.

- [ ] **Step 2: Link existing automated tests and CI jobs**

For each row identify exact test file(s), test module(s), or CI command. Distinguish unit/widget/fake-engine tests from builds, native integration tests, and real-device checks. Do not count a filename as proof of execution.

- [ ] **Step 3: Mark edge-case and platform gaps**

For each area mark whether empty/malformed data, repeated/concurrent actions, timeout/partial failure, restart/cleanup, and platform permission/system state are covered, not covered, or not applicable; attach a reason.

**Verification:** Every documented feature area and repository-declared target platform has at least one matrix row or a specific `NOT COVERED` note; every test link exists in the current checkout.

### Task 3: Run currently executable automated checks

**Files:**
- Modify: `docs/qa/gate-test-results.md`

**Interfaces:**
- Consumes: Task 1 environment and Task 2 command inventory.
- Produces: one result record per command with exact command, working directory, timestamp, exit code, summary, and candidate HEAD.

- [ ] **Step 1: Run the complete Python guard suite using the already-present DSH Python runtime**

From repository root run:
`C:\Users\wangx\AppData\Roaming\dsh-desktop\harness\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe -B -m unittest discover -s tool/tests -p 'test_*.py'`

Record the actual test count, duration, full pass/failure summary, and exit code. Do not equate this source-contract suite with Flutter/Rust compilation or runtime tests.

- [ ] **Step 2: Run current worktree hygiene check**

Run `git diff --check`; record warnings and exit code exactly. This is not a functional test.

- [ ] **Step 3: Run Flutter checks only if pinned SDK and dependencies already exist**

From `apps/gate_gui`, when Flutter 3.44.7 and required dependencies are already present, run:
`dart format --output=none --set-exit-if-changed lib test`
`flutter analyze --no-pub`
`flutter test --no-pub`

If unavailable, record each as `NOT RUN` with the observed missing prerequisite. Do not run `pub get` or download an SDK/package.

- [ ] **Step 4: Run Rust checks only if pinned toolchain and dependencies already exist**

From repository root, when Rust 1.97.1 and required dependencies are already present, run:
`cargo fmt --all --check`
`cargo clippy --workspace --all-targets --locked --offline -- -D warnings`
`cargo test --workspace --all-targets --locked --offline`

If the repository's CI command needs network downloads, skip that networked command and record it `NOT RUN`; never substitute an incomplete result for the CI contract.

**Verification:** Reconcile every attempted command to captured exit status. For any failure, save exact failing test/error output or a bounded evidence path, then independently rerun only if a transient failure is demonstrated.

### Task 4: Publish coverage and finding summary

**Files:**
- Modify: `docs/qa/gate-functional-test-matrix.md`
- Modify: `docs/qa/gate-test-results.md`

**Interfaces:**
- Consumes: Tasks 1–3 recorded evidence.
- Produces: final statuses, not-run reasons, coverage gaps, and only reproducible defect entries with priority, environment, steps, expected/actual behavior, and evidence reference.

- [ ] **Step 1: Reconcile matrix statuses**

Change rows to `PASS` only when a relevant test was actually run for the recorded candidate. Use `FAIL` for reproduced failures, `NOT RUN` for unavailable execution, and `BLOCKED` for a stated dependency; retain separate `NOT COVERED` for absent test coverage.

- [ ] **Step 2: Document each reproducible failure**

Include exact test/command, candidate HEAD, environment, preconditions, steps, expected/actual result, and evidence. Unreproduced suspicions are “待调查”, not confirmed defects.

- [ ] **Step 3: Review artifact consistency**

Run `git diff --check`, verify all matrix evidence links resolve, verify counts match the result table, and ensure no `NOT RUN` item is described as passed.

**Verification:** The report's candidate and environment match Task 1; every failed or unrun check is visible; no product code is changed by this QA plan.

### Task 5: Real platform smoke tests — separately gated

**Files:**
- Modify: `docs/qa/gate-test-results.md` only after each separately confirmed run.

**Interfaces:**
- Consumes: a user-confirmed platform/device/VM and explicitly confirmed test actions.
- Produces: per-platform reproducible workflow and evidence; otherwise `NOT RUN` with missing device/account/network condition.

- [ ] **Step 1: Present the exact proposed workflow and effects before any system-level action**

List platform, candidate build source, install/launch steps, account/credential need, VPN/system proxy/TUN changes, data reset, and cleanup/restore steps. Wait for the user's explicit confirmation before executing steps that alter OS networking, install services, log into an account, clear data, or use live VPN credentials.

- [ ] **Step 2: Exercise approved main and recovery workflows only**

Record connect/disconnect, repeated actions, restart/exit, and recovery evidence only when available in the confirmed environment. Stop and report a failure rather than continuing destructive/system-changing scenarios.

**Verification:** Attach actual command output, screenshot/log path, platform/build identity, and restoration result; no device evidence is inferred from simulated tests.

## Plan self-review

- Spec coverage: goals/non-goals → Tasks 1–5; platform and candidate binding → Tasks 1–2; runnable checks → Task 3; evidence and defect classification → Task 4; real-platform gating → Task 5.
- No current machine can satisfy Flutter/Rust steps based on current lookup; those steps remain conditional and have an explicit `NOT RUN` outcome.
- No product code, dependency, system, or release operation is part of this plan.
- Review focus is mapped to Task 2 coverage-gaps and Task 3/5 executable evidence.
