# GateRoute 项目总览

> 状态基线：2026-12-24。当前正式发布版本 **1.0.91**，源码提交
> `412eb6b7966730816c30639c249e194cb30393b4`，远程分支 `skykov/gate:main`。
> 本文面向接手者，记录项目构成、构建与发布链路、1.0.91 交付结果和仍待补齐
> 的验收项。完整架构、服务端运维与发布细节见
> [完整对接文档](GATE-PROJECT-HANDOVER.md)，发布历史见 [维护记录](HANDOVER.md)。

## 1. GateRoute 是什么

GateRoute 是一个跨平台网络加速客户端，核心是一条 Rust 实现的 **MASQUE over
HTTP/3** 隧道（自动回退 HTTP/2），对应用提供共享同一 WARP 连接的
**TUN、SOCKS5、HTTP 代理**，并可把 WARP 流量串接到 OpenVPN、WireGuard、
Proton VPN、VPN Gate、HTTP 或 SOCKS5 出口。

用户侧由 Flutter 构建界面（21 种语言、亮/暗主题），后台引擎以当前用户
权限运行 Named Pipe 控制服务；Rust workspace 承载协议、传输、引擎、平台
集成、更新器与卸载器。桌面端支持 Windows、Linux、macOS，移动端支持
Android 与 Android TV 导航。

### 主要能力

- **传输与性能**：Rust MASQUE（HTTP/3 主路径，HTTP/2 回退），批量 UDP
  I/O，Windows send offload、Linux/Android GSO，可调 UDP 缓冲与拥塞控制
  （BBRv2，实验性 BBRv3）。
- **代理与分流**：TUN / SOCKS5 / HTTP 共用一条 WARP 连接；DIRECT / REJECT /
  PROXY 规则支持域名与 CIDR、广告规则、按国家直连；链式出口支持
  OpenVPN、WireGuard、Proton VPN、VPN Gate、HTTP、SOCKS5。
- **DNS 与诊断**：WARP 出口和直连规则支持 DoH / DoT；延迟、丢包、60 秒
  趋势，深度诊断需用户确认；本地日志脱敏，不含分析埋点。
- **配置与订阅**：Profiles / Scenes 保存和切换网络方案；Endpoint
  subscriptions 按 WARP 账户层级（Free / WARP+ / Zero Trust）导入
  HTTPS 明文 MASQUE 端点列表，支持握手延迟实测。
- **安全与平台**：强制 server-key 校验，凭据保存于系统凭据存储；桌面托盘
  与快捷方式、Android Quick Settings tile、TV 遥控导航。

## 2. 代码结构

```
apps/gate_gui/                Flutter 桌面/Android 界面与控制逻辑
  lib/state/app_controller.dart   连接、更新、清数据、退出清理的状态机
  lib/widgets/                    页面与组件
  lib/core/l10n/                  21 个 locale 的文案
  test/                           Flutter 单测/Widget 测试
crates/                       Rust workspace（13 个 crate）
  gate-core / gate-protocol       配置、协议与数据结构
  gate-transport                  MASQUE、UDP、拥塞控制等传输实现
  gate-engine                     VPN/代理引擎与策略
  gate-platform / gate-agent      平台集成、权限与系统服务
  gate-android / gate-macos-runtime
  gate-openvpn / gate-ipc / gate-geo
  gate-update / gate-uninstall    更新与卸载
tool/                         发布与仓库守卫脚本（Python 标准库）
.github/workflows/gate-build.yml  当前启用的构建、验证、产物与发布流水线
docs/                         架构、交接、QA、发布记录
```

`tool/tests/` 当前包含 204 个纯 Python 合约/守卫测试，覆盖文案键、失败码
映射、诊断文案、更新退出竞态、清数据竞态和 CI 配置等；它验证的是仓库
契约，不等同于 Flutter / Rust 运行时测试。

## 3. 版本与发布链路

### 3.1 版本来源

- `Cargo.toml` 的 workspace `version`
- `apps/gate_gui/pubspec.yaml` 的 `version: x.y.z+build`
- 发布前手工同步 25 个版本文件（`Cargo.toml`、`Cargo.lock` 中 13 个 `gate-*`
  包、`apps/gate_gui/pubspec.yaml`、21 个 l10n 版本串、`tool/gate_publish.py`
  示例；仓库没有专门的 bump 脚本）。1.0.91 的版本提交为
  `412eb6b chore(release): bump the version to 1.0.91`。

### 3.2 本次实际使用的流程

1. **开发分支整合**：本地 `gate-release` 从基线 `462c19d` 起，包含更新
   安装/下载/退出清理/清数据竞态修复与 21 语言文案补齐；代码与测试提交
   `da678c0`，文档提交 `986b865`，随后推送为 `main` 并完成版本提交
   `412eb6b`。
2. **触发完整构建**：`workflow_dispatch` 触发 `gate-build.yml`
   （`only=all`，版本输入 `auto`，分支 `main`），运行
   `51368937238`（2026-12-23T15:28Z 开始，约 16:11Z 结束，全部成功）：
   - Regression checks：Flutter `276 tests passed`，`flutter analyze`
     无问题；Rust 测试 `45 passed` 与 `1 passed`；全部 Python 守卫通过。
   - Windows x64 与 Android arm64-v8a 平台构建及 Android 单元测试通过。
   - `Collect artefacts` 生成 `latest.json` 与发布说明。
   - `Render README artwork` 按设计跳过。
3. **下载并校验产物**：从该运行下载四个构建产物和官方
   `latest.json`，在 `D:\DSH_Desktop_Work\_release\gate-1.0.91\release`
   整理后用 `gate_verify_release.py` 校验版本、大小、SHA-256、清单与
   安装包命名，结果 0 failure。
4. **发布到分发仓库**：`gh release create v1.0.91` 上传至
   `skykov/gate-dist`（release id `494859565`），资产见下表。
5. **服务器部署**：通过 SSH 将发布目录放到
   `/tmp/gate-final-51368937238`，先备份到
   `/srv/gate-backups/gate-1.0.91-before-51368937238`，再原子更新发布目录
   并重启 `gate-dist.service`。
6. **公网复核**：脚本校验 `https://dl.903333.xyz` 上 manifest、Windows/
   Android 资产大小与 SHA、说明页、VPN Gate 目录与旧版本可下载性。
   结果保存在 `D:\DSH_Desktop_Work\_release\gate-1.0.91\public-verification.txt`。

### 3.3 1.0.91 发布资产

| 资产 | 大小（字节） | SHA-256 |
| --- | ---: | --- |
| `Gate-1.0.91-windows-x64.zip` | 30,038,333 | `a55864383f392aef207c749f8e53c772738df336e2943279aa08a17f7d694448` |
| `Gate-Setup-1.0.91-x64.exe` | 21,366,211 | `ae17a86963c396a6b10ad68b56e55206be693a5ad0a1c659af2a8f92c9a8f128` |
| `gate-1.0.91-android-arm64-v8a.apk` | 20,984,808 | `2c7cf18d0380fe71e8d14c94880dee81bf290a2f26c25fb54fc86c81b3d86dda` |
| `latest.json` | 792 | `7237c4f269111f84732f4506dcde127e440240fbf46df76937bc15e503e0c805` |
| `notes-1.0.91.html` | 3,386 | `d4817ac52456a449c567cf26a2a5360748c571293324eb002bb731cd3d4d1b35` |

- GitHub Release：<https://github.com/skykov/gate-dist/releases/tag/v1.0.91>
- 分发域名：`https://dl.903333.xyz`；清单中的资产 URL 指向 GitHub Release，
  源站 `/files/<name>` 作为回退。
- `Setup.exe` 为 Inno Setup 安装器；`windows-x64.zip` 为便携包，可直接
  覆盖现有安装目录内的程序文件。

## 4. 1.0.91 的代码变更

本次发布以既有“更新安装/清数据竞态”修复补丁为基础，补齐验证并修复
CI 暴露的问题：

- `clearAllData()` 在已有原生安装器挂起时直接拒绝并返回 `false`，避免
  清数据与安装并发破坏状态；清数据面板在安装阶段显示明确原因。
- `installDownloadedUpdate()` 在退出清理或清数据中拒绝安装；失败时保证有
  可本地化的兜底文案。
- `downloadUpdate()` 在退出清理开始后不再发起；`_disconnectForExit()`
  取消下载、递增代际并复位 `downloading/verifying` 阶段的 `updatePhase`
  为 `idle`，同时不触碰已就绪的安装包。
- 21 个 locale 补齐 `SYSTEM_PROXY_APPLY_FAILED` 与相关诊断文案；新增
  Flutter 回归/Widget 测试、Python 守卫及 CI 步骤。
- CI 还修复了两个本地跑不到比对的编译问题：`clear_data_panel.dart` 与
  `clear_data_panel_test.dart` 缺少 `app_models.dart` 导入。

对应测试：

- `apps/gate_gui/test/audit_cleanup_test.dart`（更新安装/清数据/退出下载）
- `apps/gate_gui/test/clear_data_panel_test.dart`（清数据面板提示）
- `tool/tests/test_gate_clear_install_feedback.py`
- `tool/tests/test_gate_update_exit_race.py`

## 5. 构建机与本机环境

- 仓库要求 Flutter 3.44.7（commit `84fc5cbb223bc12f83d65b647ff8a56caf779ffd`）与
  Rust 1.97.1；本机 DSH 会话内 `flutter`、`dart`、`cargo`、`rustc` 不在
  PATH，完整 Dart/Rust 验证在 GitHub Actions 上完成。
- 本轮本地复跑通过：`D:\Tools\bin\python.cmd -B -m unittest discover -s
  tool/tests -p test_*.py`，204 tests，`OK`（2026-12-24 00:31，exit 0）；
  `git diff --check` exit 0（仅有一个既有 CRLF 警告）。
- GitHub CLI 已登录 `skykov`，具备 repo/workflow 权限；SSH 部署使用
  `D:\DSH_Desktop_Work\_tmp\gate_id`，主机 `ubuntu@168.107.49.56`。
- 历史工作流 `.github/workflows/ci.yml` 处于禁用状态；实际使用
  `.github/workflows/gate-build.yml`，其 `only=verify` 适合只跑验证，
  `only=all` 才会产出 Windows/Android 发布包。

## 6. 本机安装状态（2026-12-24）

- 安装目录：`D:\Program Files\Gate`，当前程序文件已覆盖为 1.0.91。覆盖前
  备份 `D:\DSH_Desktop_Work\_backups\Gate-1.0.90-install-before-1.0.91.zip`
  （31,153,991 字节）。
- 安装包为 296 个文件；保留原有 `gate-install.json`、`unins000.dat`、
  `unins000.exe`。逐个文件 SHA-256 对比 0 不一致，`Gate.exe` 文件版本与
  产品版本均为 `1.0.91+91`。
- 启动验证：`Gate.exe`（PID 5212）与 `gate-engine`（PID 40336）均响应；
  `gui.jsonl` 记录 `2026-12-23T16:28:22Z started`，引擎日志显示命名管道
  控制服务就绪。
- 未以管理员身份重跑安装器，Windows 卸载登记项中的 `DisplayVersion` 仍显示
  `1.0.90`；这是注册表登记未刷新，不影响已覆盖的 1.0.91 程序文件。下次用
  `Gate-Setup-1.0.91-x64.exe` 正常安装即可同步登记项。
- 旧系统服务 `GateAgent` 处于 Stopped；当前用户态引擎不依赖它。

## 7. 发版检查清单（下次照做）

1. 从最新 `main` 开分支；保留历史发布资产，不覆盖旧版本文件。
2. 运行本地 Python 守卫与 `git diff --check`，能用 Flutter/Rust 时再跑对应
   测试。
3. `gh workflow run gate-build.yml --repo skykov/gate --ref main -f only=all
   -f version=auto`，等待全部 job 成功。
4. 下载 CI 产物：Windows zip、`Gate-Setup-*-x64.exe`、Android apk、
   `latest.json`、`notes-*.html`。
5. 用 `gate_publish.py` / `gate_verify_release.py` 校验版本与哈希一致性；
   资产 URL 指向 `skykov/gate-dist` Release，源站 `/files/<name>` 保留为回退。
6. 部署前服务器备份到 `/srv/gate-backups/gate-<version>-before-<run>`；
   保留旧版本和目录索引。
7. 创建 `skykov/gate-dist` GitHub Release，再上传到服务器并重启
   `gate-dist.service`。
8. 用公网脚本复核 manifest、新版本资产、说明页、旧版本与目录数据；把
   结果、备份路径、commit、run id 写回 `HANDOVER.md` 与本文件。

## 8. 已知边界与待办

- 真实 VPN 连接、TUN 路由、系统权限、真实设备（尤其 macOS/Linux/Android）
  尚未在本轮验收；GitHub Actions 只验证到构建与测试层。
- Windows 上的“退出清理/安装竞态”只有 Dart 回归与 Python 守卫，未做真实
  安装器交互的端到端验证。
- 本机安装为便携包覆盖，卸载登记版本未同步；下次正式安装时验证升级/卸载。
- `HANDOVER-2026-12-23.md` 的早期快照保留历史状态（例如未发布），以本文与
  `HANDOVER.md` 的 1.0.91 条目为最新结论。
