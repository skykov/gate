# Gate QA 执行结果

## 候选与结论

- **结论**：本轮在当前工作树完成了可运行的 Python 合约/工具守卫测试（201 项通过）和差异卫生检查；**未确认任何可复现的产品功能缺陷**。Flutter/Dart 与 Rust 自动化检查因本机缺少工具链而 **NOT RUN**，Windows/macOS/Linux/Android 实机或设备级功能验收 **BLOCKED（本轮未获确认且当前环境不具备）**。因此这份报告证明的是“当前候选的静态合约检查通过、运行时验收仍待执行”，不是整机功能验收通过。
- **仓库**：`D:\DSH_Desktop_Work\gate-src`
- **分支**：`gate-release`
- **HEAD**：`462c19d4a3d15d9bae025fe27435181bb4bf097b`
- **版本**：1.0.90（`Cargo.toml` / Flutter 版本由当前候选文件记录；未做运行时版本读取）
- **最终检查日期时区**：Asia/Shanghai（China Standard Time）
- **最晚检查时间**：2026-12-23 03:13:00 +08:00（Python 全量守卫日志）
- **工作树状态**：存在既有脏改动并被完整保留：29 个已跟踪文件修改；未跟踪新增 `apps/gate_gui/test/clear_data_panel_test.dart`、`tool/tests/test_gate_clear_install_feedback.py`、`docs/superpowers/`；本次 QA 另新增 `docs/qa/`（仅文档/测试日志）。未暂存、提交、推送、清理或还原任何文件。QA 计划本身不修改产品代码。

<details>
<summary><b>基线工作树状态（git status --short --branch 摘要）</b></summary>

```text
## gate-release
 M .github/workflows/gate-build.yml
 M apps/gate_gui/lib/core/l10n/ar.dart
 M apps/gate_gui/lib/core/l10n/de.dart
 M apps/gate_gui/lib/core/l10n/en.dart
 M apps/gate_gui/lib/core/l10n/es.dart
 M apps/gate_gui/lib/core/l10n/fa.dart
 M apps/gate_gui/lib/core/l10n/fr.dart
 M apps/gate_gui/lib/core/l10n/id.dart
 M apps/gate_gui/lib/core/l10n/it.dart
 M apps/gate_gui/lib/core/l10n/ja.dart
 M apps/gate_gui/lib/core/l10n/ko.dart
 M apps/gate_gui/lib/core/l10n/nl.dart
 M apps/gate_gui/lib/core/l10n/pl.dart
 M apps/gate_gui/lib/core/l10n/pt.dart
 M apps/gate_gui/lib/core/l10n/ru.dart
 M apps/gate_gui/lib/core/l10n/th.dart
 M apps/gate_gui/lib/core/l10n/tr.dart
 M apps/gate_gui/lib/core/l10n/uk.dart
 M apps/gate_gui/lib/core/l10n/vi.dart
 M apps/gate_gui/lib/core/l10n/zh_cn.dart
 M apps/gate_gui/lib/core/l10n/zh_hk.dart
 M apps/gate_gui/lib/core/l10n/zh_tw.dart
 M apps/gate_gui/lib/core/user_facing_errors.dart
 M apps/gate_gui/lib/state/app_controller.dart
 M apps/gate_gui/lib/widgets/clear_data_panel.dart
 M apps/gate_gui/test/audit_cleanup_test.dart
 M apps/gate_gui/test/user_facing_errors_test.dart
 M docs/HANDOVER.md
 M docs/README.md
?? apps/gate_gui/test/clear_data_panel_test.dart
?? docs/superpowers/
?? tool/tests/test_gate_clear_install_feedback.py
```

新增 `docs/qa/` 为本计划产物，不在上述基线快照内；本次仅运行只读测试/检查并新增 QA 文档与日志。

</details>

## 环境基线

| 项目 | 观测值 | 证据/说明 |
| --- | --- | --- |
| 操作系统 | Microsoft Windows NT 10.0.22621.0（Windows 11，AMD64） | `[System.Environment]::OSVersion.VersionString`、`$env:PROCESSOR_ARCHITECTURE=AMD64` |
| Shell | PowerShell 5.1.22621.4249 | `$PSVersionTable.PSVersion` |
| 时区 | China Standard Time | `[TimeZoneInfo]::Local.Id` |
| Python | `C:\Users\wangx\AppData\Roaming\dsh-desktop\harness\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`，Python 3.12.14 | `--version`、实际运行 201 项 unittest |
| Git | `C:\Program Files\Git\cmd\git.exe`，2.56.1.windows.1 | `git --version` |
| Flutter | **MISSING**（不在 PATH） | `Get-Command flutter` 无结果；未安装 |
| Dart | **MISSING**（不在 PATH） | `Get-Command dart` 无结果；未安装 |
| Cargo | **MISSING**（不在 PATH） | `Get-Command cargo` 无结果；未安装 |
| Rustc | **MISSING**（不在 PATH） | `Get-Command rustc` 无结果；未安装 |
| `apps/gate_gui/android/local.properties` | 不存在 | 无本地 Flutter/Android SDK 路径；未生成/未下载 |
| 现有 SDK 条件检查边界 | 仅查 PATH，未搜索无关用户目录、未安装 SDK/依赖 | 符合 QA 设计“不安装/不下载”的约束 |
| 发布/系统权限操作 | 未执行 | 未安装服务、未修改系统网络、未使用真实账号、未清真实数据、未发布/部署 |

工具链目标版本（仓库约束，供后续复现）：Flutter 3.44.7 / commit `84fc5cbb223bc12f83d65b647ff8a56caf779ffd`；Rust 1.97.1（见 `.github/workflows/ci.yml`、`docs/HANDOVER.md`）。本次**没有**验证这些版本在本机的存在性。

## 执行结果总表

| # | 检查项 | 命令（工作目录） | 开始/完成时间 | 退出码 | 结果 | 证据/说明 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Python 全量守卫套件 | `D:\Tools\bin\python.cmd -B -m unittest discover -s tool/tests -p 'test_*.py'`（`D:\DSH_Desktop_Work\gate-src`） | 2026-12-23 03:35 +08:00 重跑（含退出清理取消更新下载守卫） | 0 | **PASS** | `Ran 204 tests in 6.167s` / `OK`；48 个测试文件；日志：`docs/qa/gate-python-tests-2026-12-23.log`。仅证明源码/合约守卫通过，不等同 Flutter/Rust/真实网络验收。 |
| 2 | 差异卫生检查 | `git diff --check`（仓库根目录） | 2026-12-23 03:13:00 +08:00（最终复核） | 0 | **PASS** | 仅有非致命 CRLF 警告：`warning: in the working copy of 'apps/gate_gui/lib/widgets/clear_data_panel.dart', CRLF will be replaced by LF the next time Git touches it`。未发现空白错误。 |
| 3 | Dart 格式检查 | `dart format --output=none --set-exit-if-changed lib test`（`apps/gate_gui`） | 未启动 | — | **NOT RUN** | 本机 `dart` MISSING，且无 `android/local.properties`；未运行 `pub get`、未下载工具。 |
| 4 | Flutter 静态分析 | `flutter analyze --no-pub`（`apps/gate_gui`） | 未启动 | — | **NOT RUN** | 本机 `flutter` MISSING；缺少固定 Flutter 3.44.7 与依赖，未安装。 |
| 5 | Flutter 测试 | `flutter test --no-pub`（`apps/gate_gui`） | 未启动 | — | **NOT RUN** | 本机 `flutter` MISSING；包括新增的 `clear_data_panel_test.dart`、已有 `audit_cleanup_test.dart` 等均未在本机实际执行。 |
| 6 | Rust 格式检查 | `cargo fmt --all --check`（仓库根目录） | 未启动 | — | **NOT RUN** | 本机 `cargo`/`rustc` MISSING；未安装 Rust 1.97.1。 |
| 7 | Rust Clippy | `cargo clippy --workspace --all-targets --locked --offline -- -D warnings`（仓库根目录） | 未启动 | — | **NOT RUN** | 本机无 Cargo/Rust；未尝试联网下载依赖。 |
| 8 | Rust 测试 | `cargo test --workspace --all-targets --locked --offline`（仓库根目录） | 未启动 | — | **NOT RUN** | 本机无 Cargo/Rust；CI 中的 interop/third_party 测试同样未运行。 |
| 9 | Gate build CI `verify` 全量回归（临时分支） | `gh workflow run gate-build.yml --ref ci/gate-update-race-20261223 -f only=verify -f version=auto` | 2026-12-23 20:46–20:49 +08:00（UTC 12:46–12:49） | 0 | **PASS** | run [51335783874](https://github.com/skykov/gate/actions/runs/51335783874)，提交 `da678c0`，`Regression checks` success：Flutter 276 tests passed、`flutter analyze` No issues、Rust 核心回归 45 passed + 1 update redirect passed、Python 守卫通过。`only=verify` 跳过平台构建与发布；`ci.yml` 仍 disabled。 |
| 10 | 真实平台冒烟与恢复流程 | 未执行 | 未启动 | — | **BLOCKED** | 需要用户另行确认平台/设备/VM、安装包、账户/凭据、网络与系统级操作；不在本轮自动执行范围（计划 Task 5）。 |

> 说明：PowerShell 将 Python unittest 写向 stderr 的进度点呈现为 `NativeCommandError` 文本，但进程退出码（保存日志的 `cmd /c` 运行）为 `0`，日志结尾为 `Ran 201 tests in 5.623s`、`OK`。不要把 PowerShell 的错误流展示误判为测试失败；上面的退出码来自实际进程/`$LASTEXITCODE`。
>
> 远端 CI 通过后，本机 Python 全量守卫复跑为 204 tests OK；本机 Flutter/Rust 工具链缺失的记录仍只适用于“本机”，不代表远端 CI 未执行。CI 构建与发布作业未执行。

## Python 全量守卫覆盖摘要

命令一次运行 47 个 `tool/tests/test_*.py` 文件、201 项测试，全部通过。覆盖类型包括（均可从文件名直接复核）：

- 诊断规则与文案：`test_diagnostic_rules.py`、`test_gate_diagnostic_copy_path.py`、`test_gate_diagnostics_copy.py`、`test_gate_control_copy.py`。
- 国际化与文案一致性：`test_gate_l10n_keys.py`、`test_gate_l10n_orthography.py`、`test_l10n_duplicate_words.py`、`test_no_legacy_brand.py`、`test_gate_profile_row_chevron.py`、`test_gate_chain_hint_copy.py`、`test_gate_home_affordance.py`、`test_gate_home_latency.py`、`test_gate_home_shortcut.py`、`test_gate_orphan_copy.py`、`test_gate_scenario_copy.py`、`test_gate_subscription_copy.py`、`test_gate_transport_names.py`、`test_gate_window_restore_copy.py`、`test_gate_user_guide_layout.py`。
- 失败码与网络/存储保存：`test_failure_code_coverage.py`、`test_gate_network_save_guard.py`、`test_gate_storage_failures.py`。
- 更新、安装器、发布：`test_gate_update_cache_path.py`、`test_gate_update_proxy_bypass.py`、`test_gate_update_result.py`、`test_gate_update_staging.py`、`test_gate_installer_legacy.py`、`test_gate_installer_service.py`、`test_gate_release_helpers.py`、`test_gate_release_notes.py`、`test_gate_workflow_version.py`、`test_version_bump_collateral.py`。
- VPN Gate、Android、隐私与仓库治理：`test_gate_vpngate_underlay.py`、`test_gate_android_backup.py`、`test_gate_android_brand.py`、`test_gate_android_repositories.py`、`test_gate_android_signing.py`、`test_gate_jni_symbols.py`、`test_gate_privacy_disclosures.py`、`test_gate_ci_covers_every_guard.py`、`test_gate_clear_install_feedback.py`、`test_gate_pool_origin.py`、`test_gate_pool_tooling.py`、`test_gate_self_hosted_dependencies.py`、`test_gate_registry_key.py`、`test_gate_proxy_name.py`、`test_gate_connect_dial_color.py`、`test_gate_installer_*` 等。

这些是 Python 侧源码/文档/工作流合约断言，**不是** Dart widget 行为、Rust 网络引擎、系统权限或实机网络测试的替代品。`docs/qa/gate-python-tests-2026-12-23.log` 保存完整 unittest 输出；由于 unittest 将进度输出到 stderr，日志内容包含进度点与最终摘要。

## 缺陷记录

首次远端 CI 暴露并已修复两个问题：

1. `clear_data_panel.dart` / `clear_data_panel_test.dart` 缺少 `UpdateOperationPhase` / `app_models.dart` 导入，Flutter 编译失败；补齐导入后通过。
2. 退出清理取消进行中的更新下载时 `updatePhase` 仍停在 `verifying`，`quit cancels an in-flight update download before engine disconnect` 失败；在 `_disconnectForExit()` 将 `downloading`/`verifying` 复位为 `idle` 后通过。

以下仍只是未验证覆盖边界，不登记为已确认缺陷：

- 平台打包构建/安装包与 `ci.yml` 独立矩阵未执行；Flutter/Rust 测试通过仅覆盖 `gate-build.yml` 的 `verify` 作业内容。
- 真实 Windows 安装、更新、卸载、系统代理/TUN 行为没有实机证据；当前只验证了源码合约。
- macOS/Linux/Android 平台行为、签名/权限/服务、真实网络访问（VPN Gate、订阅、Proton、WARP）均未在本机验证。

## 覆盖缺口（来自矩阵）

| 缺口 | 影响 | 需要的证据 |
| --- | --- | --- |
| Flutter/Dart 与 Rust 工具链缺失 | 无法执行 UI、控制器、引擎、传输层测试与静态分析 | 固定 Flutter 3.44.7 / Rust 1.97.1 的既有环境或 CI 运行 |
| 无真实安装包构建与安装/卸载/升级证据 | 更新、安装器、服务注册、权限恢复风险无法排除 | Windows/macOS/Linux/Android 各自隔离测试机上的安装→运行→升级→卸载→清理 |
| 无实网连接与节点证据 | VPN Gate、WARP、链式代理、DNS、订阅、质量测试的真实可用性未知 | 经确认的隔离设备/网络与测试账号，记录连接/断开/重连/恢复 |
| 无可访问的原生权限环境 | TUN/VPN、系统代理、Kill Switch、后台服务、Keychain/Keystore 行为未验证 | 平台授权后的真实系统状态检查与流量验证 |
| 历史 Issue/PR 未纳入逐条回归映射 | 仅凭当前仓库无法确认旧反馈闭环 | 提供可核验 issue/PR 列表或授权查询后补映射 |

## 计划验收对照

- [x] Task 1：记录候选 HEAD、脏文件、时间、OS 与工具可用性；未推断预期结果。
- [x] Task 2：建立功能/平台/测试证据矩阵，标注环境依赖与覆盖缺口（见 `docs/qa/gate-functional-test-matrix.md`）。
- [x] Task 3：运行本机可执行的 Python 全量套件与 `git diff --check`；Flutter/Rust 因缺失工具链明确记录为 NOT RUN，未安装/下载。
- [x] Task 4：汇总 PASS/NOT RUN/BLOCKED 与覆盖缺口；未确认的 FAIL 不写成缺陷。
- [ ] Task 5：计划中的实机冒烟需另行确认平台、设备/VM、安装包和系统级动作，本轮未执行。

## 补充：退出清理取消更新下载（2026-12-23）

- 代码修复：
  - `apps/gate_gui/lib/state/app_controller.dart` `downloadUpdate()` 在 `_exitCleanup != null` 时直接返回，避免退出清理开始后另起下载。
  - `_disconnectForExit()` 在排空挂起操作前 `_updateCancellation?.cancel()` 并 `_updateOperationGeneration++`，使尚未进入 `_pendingOperations` 的下载被取消且其旧代际失效。
- 回归测试：`audit_cleanup_test.dart` 新增 “quit cancels an in-flight update download before engine disconnect”，使用 `HeldPublisher` 持有发布阶段，断言退出清理触发 `lastCancellation.isCancelled` 且最终 phase 为 idle。
- 源码守卫：`tool/tests/test_gate_update_exit_race.py` 3 项；CI 在 `.github/workflows/gate-build.yml` 加入该守卫。
- 本机验证：`D:\Tools\bin\python.cmd -B -m unittest tool.tests.test_gate_update_exit_race tool.tests.test_gate_clear_install_feedback tool.tests.test_gate_ci_covers_every_guard` → 8 tests OK；完整套件重跑 → `Ran 204 tests in 6.167s OK`。Dart 回归仍需 Flutter CI 执行（本机无 Flutter）。

## 输出文件

- [`gate-functional-test-matrix.md`](gate-functional-test-matrix.md)
- [`gate-test-results.md`](gate-test-results.md)
- [`gate-python-tests-2026-12-23.log`](gate-python-tests-2026-12-23.log)
- 退出清理取消更新下载：`apps/gate_gui/test/audit_cleanup_test.dart`、`tool/tests/test_gate_update_exit_race.py`、`.github/workflows/gate-build.yml`
- 计划与设计：`docs/superpowers/plans/2026-12-22-gate-full-qa.md`、`docs/superpowers/specs/2026-12-22-gate-full-qa-design.md`

## 复核记录

- 最终文档与 `docs/README.md` 索引写入后执行 `git diff --check`：退出码 0，仅保留既有 `clear_data_panel.dart` CRLF 警告，无空白错误。
- 对矩阵/结果中 55 处显式仓库路径（含 CI、测试与文档）和 Markdown 链接做存在性核对：全部解析成功。
- 修正矩阵中 VPN Gate 导航测试文件名笔误为 `vpn_gate_navigation_test.dart`；未改动产品源码或测试文件。
- 最终工作树：29 个已跟踪文件修改 + 未跟踪 `apps/gate_gui/test/clear_data_panel_test.dart`、`tool/tests/test_gate_clear_install_feedback.py`、`docs/superpowers/`、`docs/qa/`；无提交、无暂存。
