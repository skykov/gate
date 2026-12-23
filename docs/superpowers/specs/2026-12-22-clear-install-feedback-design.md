# 安装中清空数据的局部反馈

用户已选择并要求实施方案 1：只在 ClearDataPanel 的清空请求返回 false 且控制器仍为 installing 时，显示现有本地化键 `diag_fail_UPDATE_INSTALL_IN_PROGRESS`。该分支优先于旧的 lastError；其他失败保持 lastError / operation_failed 回退。

## 方案与范围
- 采用 UI 局部分支：不修改 clearAllData 的 bool 接口，不写全局 lastError，不新增翻译。
- 未采用结构化返回原因：为此单一提示扩大控制器接口没有必要。
- 未采用仅禁用按钮：已打开的确认弹窗仍需明确反馈。
- 新增 Widget 回归覆盖弹窗打开后安装状态变化、有/无旧错误；保留通用清理失败的回归覆盖。
- 将新测试接入现有 Gate CI。保留全部既有工作树改动；不安装、不提交、不推送、不发布。

## 验收边界
控制器仍保护数据，面板显示安装中原因且不使用过期错误。Flutter 3.44.7 的测试、analyze 和 format 若本机缺运行器，则明确记为待 CI；Python 守卫不等价于 Widget 运行。
