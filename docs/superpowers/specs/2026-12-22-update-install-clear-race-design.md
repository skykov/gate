# 2026-12-22 更新安装与清空数据竞态设计

## 意图
避免更新安装器已进入原生交接后，清空数据仍同时调用引擎擦除状态；目标是保护安装期间的数据操作顺序，覆盖确认弹窗打开后安装状态变化的边界。

## 方案
- **控制器入口拦截（已由用户选择）**：`clearAllData()` 在设置清理状态之前检查 `updatePhase == UpdateOperationPhase.installing`；若正在安装，直接返回 `false`，不启动数据清理。
- 等安装完成后继续清理：可能等待原生安装器很久，且安装交接可能触发应用退出。
- 仅调整 UI 确认弹窗：控制器没有并发防线，过期弹窗仍可触发清理。

## 范围与约束
- 仅涉及 `apps/gate_gui/lib/state/app_controller.dart` 和 `apps/gate_gui/test/audit_cleanup_test.dart`；在清空入口拦截，不改变更新安装流程与既有本地化文案。
- 测试以挂起的更新安装器作为同步点，调用 `clearAllData()`，断言清理被拦截且引擎未收到 `clearAllData`；释放安装器后确认正常结束。
- 本机未发现 Flutter/Dart SDK；若 Flutter 测试无法执行，保留测试与源契约检查结果，并明确要求 CI 用固定 Flutter 3.44.7 执行 `audit_cleanup_test.dart`。
- 非目标：取消已派发的原生安装、重构通用 `_run` 队列、改写清空数据错误提示。

## 验收
1. 新回归测试能证明“安装中清空”不会调用引擎清除。
2. 相关 Flutter 测试及现有 Python 源契约检查通过；若环境缺少 Flutter，则记录未执行项，不宣称 Flutter 回归通过。
3. 保留当前用户已有的 25 个源文件改动；不提交、不推送、不发布。
