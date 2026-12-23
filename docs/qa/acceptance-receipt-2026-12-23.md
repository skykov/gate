# Gate 验收回执（2026-12-23）

> 本回执记录 2026-12-23 的用户授权动作："授权推临时分支跑 CI，不发布，验完汇报。"
> 结论以仓库与 GitHub Actions 实际输出为准；本机 Python 通过不等于真实平台/网络已验证。

## 1. 基线

- 仓库：`D:\DSH_Desktop_Work\gate-src`
- 本地分支：`gate-release`
- 接手基线：`462c19d4a3d15d9bae025fe27435181bb4bf097b`
- 版本：`1.0.90`
- 接手时 25 个原有已跟踪修改未回退；本轮修复与测试已整理进代码验证提交。

## 2. 授权所做修改与提交

- 在 `gate-release` 上将本轮修复/文档整理提交；提交历史经三次 amend 后为：
  - 最终代码验证提交：`da678c02a34e811157c98644a697b45d29922def`
  - 提交标题：`fix(gate): guard update install and download against exit and clear races`
  - 42 个文件，`+1317/-8`
- 推送到临时分支：`origin/ci/gate-update-race-20261223`（`skykov/gate`），未推送 `gate-release`，未发布任何版本。
- 未修改或启用 GitHub 工作流开关；旧 `ci.yml` 处于 disabled 状态，未启用它。

## 3. 本机已执行

| 检查 | 命令 | 结果 |
| --- | --- | --- |
| Python 全量守卫（接手后/修复前基线） | `D:\Tools\bin\python.cmd -B -m unittest discover -s tool/tests -p 'test_*.py'` | `Ran 204 tests` / `OK`；退出码 0 |
| 空白/补丁检查 | `git diff --check` | 退出码 0；仅有 CRLF 提示 |
| 工具链探测 | `flutter`/`dart`/`cargo`/`rustc` | 不在本机 PATH；未安装工具链 |

本机没有 Flutter/Rust/Docker runner，因此本机不伪报 Dart/Rust/完整 CI 通过。

## 4. GitHub Actions 全量回归结果（PASS）

- 工作流：`Gate build`（`.github/workflows/gate-build.yml`）
- 触发方式：`workflow_dispatch`，`only=verify`，`version=auto`
- 运行：**51335783874**，分支 `ci/gate-update-race-20261223`
- 被验证提交：`da678c02a34e811157c98644a697b45d29922def`
- 状态：**completed / success**
- 时间：2026-12-23T12:46:50Z → 12:49:41Z（UTC）
- 链接：https://github.com/skykov/gate/actions/runs/51335783874
- 有效作业：`Regression checks`，全部非跳过步骤成功，包括：
  - Python 合约/工具守卫步骤全部通过
  - **Flutter regression tests：276 tests passed**
  - `flutter analyze`：`No issues found! (ran in 6.4s)`
  - **Core VPN Gate regression tests：45 passed; 0 failed**；另 1 个 update redirect 测试通过
- 跳过作业：`Render README artwork`、`Windows x64`、`Android arm64-v8a`、`Collect artefacts`（`only=verify` 不构建、不发布）。
- 未触发发布/更新分发，未改动 `gate-dist`、CDN、`latest.json` 或任何线上资产。

### 首次 CI 运行暴露并修复的两个问题

1. `clear_data_panel_test.dart` / `clear_data_panel.dart` 缺少 `UpdateOperationPhase` / `app_models.dart` 导入，导致 Flutter 编译失败；已补齐导入。
2. 退出清理取消正在进行的更新下载时，下载 token 与代际已失效，但 `updatePhase` 仍停留 `verifying`，导致 `quit cancels an in-flight update download before engine disconnect` 断言失败；已在 `_disconnectForExit()` 将 `downloading`/`verifying` 复位为 `idle`（保留 `ready` 包）。最终运行已通过。

## 5. 未验证 / 保留缺口

- `ci.yml` 处于 disabled 状态，未执行其中独立矩阵；本轮执行的是启用的 `gate-build.yml` 的 `verify` 全量回归作业。
- 平台安装包构建（Windows/Android 等）未执行，因为 `only=verify` 只跑回归。
- 真实平台、真实网络、系统权限、签名/供应链/发布/CDN 回滚仍为 NOT RUN/BLOCKED；见 `docs/qa/gate-functional-test-matrix.md` 与 `docs/qa/gate-test-results.md`。
- 旧对话 `session-f70b94be-8224-4eb8-a0c3-273c73a2b601` 尚未删除。

## 6. 验收结论

- 本机 Python 源码/合约守卫：**PASS（204/204）**。
- 当前代码提交（`da678c0`）的 GitHub Actions `gate-build` verify 全量回归：**PASS**（Flutter 276 通过、Rust 核心回归 45+1 通过、Python 守卫通过、analyze 无问题）。
- 构建与发布：**未执行**（按授权仅跑 CI 验证，不发布）。
