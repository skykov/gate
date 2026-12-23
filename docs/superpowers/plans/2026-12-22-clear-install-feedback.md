# Clear-install feedback Implementation Plan

> **For agentic workers:** Use executing-plans in the current session; preserve the existing dirty worktree. No commit or push.

**Goal:** 清空被安装中防护挡住时，面板显示具体原因而非通用或过期错误。
**Architecture:** ClearDataPanel 在 false 返回后优先检查 installing，其余分支不变；Widget 测试走真实弹窗和 AppController。
**Tech Stack:** Dart / Flutter 3.44.7，现有 Python unittest。
**Spec:** `docs/superpowers/specs/2026-12-22-clear-install-feedback-design.md`

## Global Constraints
- 只修改面板、新增测试和 CI 测试入口；不修改控制器接口/全局错误，不新增本地化键。
- 本机缺 Flutter/Dart；遵循用户先前接受的待 CI 验证方式，不宣称动态红绿通过。
- 不安装、不提交、不推送、不发布。

## Review Focus
- 旧确认弹窗仍走真实 clearAllData 防护。
- 安装中原因优先于旧 lastError，且不改 lastError。
- 非安装清理失败沿用通用错误回退。
- 取消弹窗不触发清理或错误反馈。
- 新 Widget 测试必须在 Gate CI 的目标测试列表中。

## Task 1: 面板局部反馈
**Files:** `apps/gate_gui/lib/widgets/clear_data_panel.dart`、`apps/gate_gui/test/clear_data_panel_test.dart`、`tool/tests/test_gate_clear_install_feedback.py`、`.github/workflows/gate-build.yml`。
**Interfaces:** consumes `Future<bool> clearAllData()`、`UpdateOperationPhase.installing`；保留全部签名。
- [x] 先写真实弹窗测试：打开确认后进入 installing，有旧错误时显示现有安装中提示，保留 lastError。
- [x] 补充取消确认弹窗不显示失败提示的回归。
- [x] 尝试 Flutter 测试：命令 `flutter test --no-pub test/clear_data_panel_test.dart`，PowerShell 报 `flutter` 未识别；未安装 SDK。
- [x] 实施局部分支，接入 Flutter CI 测试及全守卫 Python CI。
- [x] 全部 Python 守卫：`python -B -m unittest discover -s tool/tests -p 'test_*.py'` → 201 tests、OK、exit 0。
- [x] 新增守卫 + 覆盖检查：`python -B -m unittest tool.tests.test_gate_clear_install_feedback tool.tests.test_gate_ci_covers_every_guard` → 5 tests、OK、exit 0。
- [x] `git diff --check` exit 0；Git 提示 `apps/gate_gui/lib/widgets/clear_data_panel.dart` 工作副本 CRLF 后续会转 LF（仅换行提示）。
- [ ] Flutter Widget 测试、Dart format/analyze：待 pinned Flutter 3.44.7 CI 执行。
- [ ] 最终验证工作树差异后再报告；不提交/推送。
