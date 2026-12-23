# 更新安装期间拦截清空数据 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use executing-plans to implement this single task in the current session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 更新安装进行中调用 `clearAllData()` 返回 false，且不擦除引擎、偏好或已验证安装包。

**Architecture:** 在清空入口现有重入/销毁防护中增加 installing 检查，先于任何状态变更与 await。测试以真实 AppController 驱动挂起的 FakeEngineClient 安装边界，复用当前测试框架；不重构队列。

**Tech Stack:** Dart / Flutter 3.44.7；现有 Python unittest 契约检查。

**Spec:** `docs/superpowers/specs/2026-12-22-update-install-clear-race-design.md`（用户于 2026-12-22 批准）。

## Global Constraints
- 保留现有 25 个源文件改动；本任务只增量修改控制器和 audit_cleanup_test.dart。
- 不安装 SDK，不提交、不推送、不发布。
- 正常优先执行 Flutter 红绿循环；若 SDK 缺失，先报告缺失。用户若批准在此条件下继续，仅交付待 CI 验证的实现，不宣称动态回归通过。
- 不新增依赖、本地化文案或通用排队机制。

## Review Focus
- 原生安装调用已派发：清理返回 false，零引擎擦除调用。
- 预先打开的确认弹窗：直接调用控制器也得到同样保护。
- 拦截无副作用：偏好、onboarding、安装阶段及包路径不变。
- 失败安装返回 ready 后：允许后续正常清理，避免永久禁用。
- 挂起测试失败：finally 释放 completer 并等待安装结束，不遗留未完成任务。

## Task 1: 入口防护与行为回归

**Files:**
- Modify: `apps/gate_gui/lib/state/app_controller.dart`，`Future<bool> clearAllData()` 入口。
- Test: `apps/gate_gui/test/audit_cleanup_test.dart`，新增挂起安装测试 double 与两条行为测试。

**Interfaces:** consumes `Future<void> installDownloadedUpdate()`、`Future<bool> clearAllData()`；produces 相同签名，新增 installing 时无副作用返回 false 的语义。

- [x] 写测试 `clearing data is refused while the native installer is pending`：等待 installEntered；断言 await clearAllData() == false、clearCalls == 0、busy 仍 true、phase 仍 installing、path 和 onboarding/偏好保持；finally 释放安装器并等待操作结束。
- [x] 写测试 `clearing data is allowed again after a retryable install failure`：安装返回保留已验证包的 `UPDATE_INSTALL_PERMISSION_DENIED`，确认 ready，再清理成功且 clearCalls == 1。
- [x] 尝试运行 `flutter test --no-pub test/audit_cleanup_test.dart`；未能启动：当前 PowerShell 找不到 `flutter`，不是红测通过。
- [x] 用户明确批准缺 SDK 时继续后，在入口检查增加 `updatePhase == UpdateOperationPhase.installing`，位置早于任何清理状态变更。
- [x] 尝试相关 Flutter 测试、`flutter analyze --no-pub` 和 Dart format；都未运行：`flutter` / `dart` 可执行文件不在 PATH，仓库 `apps/gate_gui/android/local.properties` 也缺失。未安装 SDK。
- [x] 执行 `python -B -m unittest discover -s tool/tests -p 'test_*.py'`：198 tests，5.747s，OK，exit 0；`git diff --check` exit 0。
- [x] 审阅最终增量 diff，确认新防护早于清理副作用、两个测试覆盖拦截与恢复；不创建 git commit。

## Execution Evidence
- 2026-12-22: controller guard is at `apps/gate_gui/lib/state/app_controller.dart:3178-3185`; regression tests and `HeldInstallerEngine` are in `apps/gate_gui/test/audit_cleanup_test.dart:148-168,576-629`.
- Python contract suite passed (198/198); Flutter behavior, analyzer and formatter remain pending CI on Flutter 3.44.7 because no local runner exists.
- Read-only independent review returned no confirmed behavior defect; it independently checked the guard ordering, held-installer cleanup, retryable error code and FakeEngineClient clear behavior.
- Worktree retains prior 25 code edits; no commit, push or release action was taken.
