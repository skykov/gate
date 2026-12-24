# Gate 项目完整对接文档

> 状态基线：2026-12-24（Asia/Shanghai）
> 当前正式版本：**1.0.91**
> 当前 `main` 提交：`412eb6b7966730816c30639c249e194cb30393b4`
> 本文是 Gate 项目当前完整对接入口；历史交接记录保留为档案，若与现状不一致，以本文、当前代码和线上实测为准。

## 0. 一页速览

| 项目 | 当前值 |
| --- | --- |
| 产品名 | Gate |
| 定位 | Rust 数据面 + Flutter 界面的跨平台 WARP 客户端，支持本地代理、链式出口、分流与 VPN Gate 目录 |
| 源码仓库 | <https://github.com/skykov/gate> |
| 本地源码 | `D:\DSH_Desktop_Work\gate-src` |
| 许可证 | 第一方代码 MIT；第三方组件保留各自许可与声明 |
| 当前版本 | 1.0.91（`Cargo.toml`、`apps/gate_gui/pubspec.yaml` 1.0.91+91） |
| 当前分支 | 本地 `gate-release` = `main` = `412eb6b` |
| 发布仓库 | <https://github.com/skykov/gate-dist>，Release 标签 `v1.0.91`（id `494859565`） |
| 官方分发站 | <https://dl.903333.xyz>（更新清单 `/latest.json`，历史文件 `/files/`，说明 `/notes/<version>/`） |
| 生产服务器 | `ubuntu@168.107.49.56`（`instance-ubuntu-22-04-play`，Ubuntu 22.04.5 LTS） |
| 生产根目录 | `/srv/gate-dist`；服务 `/opt/gate-dist/serve.py`（`gate-dist.service`，本机 8766 端口） |
| 发布构建 | GitHub Actions `Gate build`（`.github/workflows/gate-build.yml`） |
| 1.0.91 完整构建 | run [51368937238](https://github.com/skykov/gate/actions/runs/51368937238)，`main` @ `412eb6b`，全部必需 job 成功 |
| 1.0.91 验证 | Python 守卫 204 项通过；Flutter 276 项测试通过、analyze 无问题；Rust 核心 45+1 项通过；发布校验 0 failure；公网回读通过 |
| 最近一次本机安装 | `D:\Program Files\Gate` 已覆盖为 1.0.91 程序文件；卸载登记 `DisplayVersion` 仍为 1.0.90（见 §5.4） |
| 未提交改动 | VPN Gate 探针命名空间持久化修复已部署到服务器，源码仍在工作区（4 个文件，见 §8.5）；另有文档改动 |

**接手先看三件事**：

1. 生产更新清单 `latest.json` 当前指向 1.0.91，资产 URL 指向 GitHub Release，`dl.903333.xyz/files/<name>` 是源站回退；不要为了“统一域名”手工改清单。
2. 1.0.91 的合法发布产物只来自完整构建 `51368937238`；另一个 `51374969805` 只跑了 Windows（Android 与清单收集均被跳过），不能作为发布来源。
3. VPN Gate 定时探测的命名空间已改为每次启动前自动重建，并已上线；相关 4 个源码文件尚未提交，不要覆盖或回退。

---

## 1. 产品定位与能力

Gate 是一个独立客户端：以 Rust 实现 MASQUE（HTTP/3，HTTP/2 回退）数据面，以 Flutter 实现跨平台界面，通过系统网络集成把流量接入 WARP，并提供本地代理、链式出口、分流规则、DNS、诊断与 VPN Gate 目录等能力。Gate 与 Cloudflare 无隶属或背书关系，WARP 为其商标。

### 1.1 主要功能

- **接入方式**：TUN 系统接管、SOCKS5（`127.0.0.1:1080` / `[::1]:1080`）、HTTP 代理（`127.0.0.1:8080` / `[::1]:8080`）、Android `VpnService`；三种本地入口共享同一条 WARP 隧道。
- **MASQUE 传输**：HTTP/3 优先、HTTP/2 回退；BBRv2、实验性 BBRv3、Reno 拥塞控制；HTTP/3 多路复用；QUIC UDP 缓冲区目标 2 MiB（Windows/Android）。
- **性能优化**：批量 UDP I/O（`sendmmsg`/`recvmmsg`）、GSO/UDP_SEGMENT、Windows `UDP_SEND_MSG_SIZE`、端口/缓冲调优。
- **链式出口**：OpenVPN、WireGuard、经 WireGuard 的 WARP、Proton VPN、VPN Gate、HTTP、SOCKS5。Proton VPN 在 Windows/Linux/Android 支持账号/TOTP/游客模式的原生 WireGuard UDP；macOS 仅普通账号模式。
- **分流与规则**：`DIRECT` / `REJECT` / `PROXY`，按域名与 CIDR 匹配；Ads 规则（7 天刷新）；按国家直连（GeoIP/GeoSite，校验后原子更新，未知/损坏数据不直连）。
- **DNS**：直连 DNS 可选系统、DoH、DoT；WARP 隧道内 DNS 支持普通 DNS、DoH、DoT；TLS 指纹可选 Chrome 或 unsafe（仅 H2/H3 生效）。
- **配置与复用**：Profiles、Scenes（场景）、账号、`config.json` 导入/导出；端点订阅（Free / WARP+ / Zero Trust）。
- **诊断与观测**：延迟/丢包/网络质量 60 秒窗口、失败阶段解释、脱敏诊断导出、本地日志。
- **平台体验**：Windows/Linux/macOS 托盘与快捷键（`Ctrl+1..4`、`Ctrl+S`、`F5`）；单实例、开机启动、最小化到托盘、记住窗口位置；Android 快捷设置磁贴与 Android TV 方向键导航；21 种语言、亮/暗主题。
- **隐私与安全**：强制校验 WARP 服务器公钥；凭据保存到系统安全存储；日志/诊断默认脱敏、无统计上报；日志 INFO 级别最多保留 7 天或 20 MiB。

### 1.2 平台与默认网络参数

| 项目 | 支持/默认值 |
| --- | --- |
| Windows | Windows 10 2004（build 19041）及以上；x64-v2 / ARM64；`Gate.exe` + `gate-engine.exe` + `gate-agent.exe` 等 |
| macOS | macOS 13+，arm64/x64 DMG；当前 1.0.91 云端流水线未构建 macOS 包 |
| Linux | Ubuntu 22.04+ / Debian 12+ / Fedora；AppImage、deb、rpm；systemd 辅助组件 |
| Android | Android 8.0（API 26）+，arm64-v8a / x86_64 / armeabi-v7a / universal APK；支持 Android TV；当前云端流水线产出 arm64-v8a |
| WARP 端点（默认） | IPv4 `162.159.198.2`，IPv6 `2606:4700:103::2`，端口 443，SNI `speed.cloudflare.com` |
| 传输 | 自动：HTTP/3 → HTTP/2 回退 |
| 拥塞控制 | `cubic`（默认），可选 `bbrv2`、实验性 `bbrv3`、`reno` |
| 多路复用 | 1–8，默认 1 |
| TUN MTU | 1280 |
| WARP DNS | `1.1.1.1` / `2606:4700:4700::1111` |
| 本地代理 | SOCKS5 `127.0.0.1:1080`、`[::1]:1080`；HTTP `127.0.0.1:8080`、`[::1]:8080` |
| 界面语言 | 21 种：ar, de, en, es, fa, fr, id, it, ja, ko, nl, pl, pt, ru, th, tr, uk, vi, zh_cn, zh_hk, zh_tw |

> 包使用项目自签身份：Windows 首次安装可能提示未知发布者；macOS 未公证；APK 非 Google Play 分发。校验应以 Release 资产、SHA-256 与清单为准。

### 1.3 已知产品边界

- 不提供多路径带宽聚合；HTTP/2 回退模式没有丢包恢复/PMTU 探测能力。
- 本地诊断不能替代外部泄漏检测。
- Android 的 kill switch 随 VPN 进程结束而失效。
- 实验性 L4 模式只代理 TCP；普通 UDP 仅在 OpenVPN TCP 链式出口下可用。
- 当前 `.github/workflows/gate-build.yml` 云端发布只产出 Windows x64 与 Android arm64-v8a；macOS/Linux 及其他架构发布不在这条流水线内。

---

## 2. 总体架构

### 2.1 数据路径

```text
应用 / 浏览器 / 系统流量
   │  TUN / 系统路由      SOCKS5 127.0.0.1:1080      HTTP 127.0.0.1:8080
   │  Android VpnService（:vpn 进程）
   ▼
Flutter 界面（apps/gate_gui）
   │  本地 protobuf 请求（apps/gate_gui/lib/services/engine_client.dart）
   ▼
gate-engine（非特权桌面引擎；Named Pipe / Unix Socket 接入）
   │  配置/场景/路由/账号由 gate-core 管理（配置 schema 30）
   ▼
gate-transport / gate-protocol / gate-openvpn / gate-geo
   ├─ 主隧道：MASQUE CONNECT-IP over HTTP/3，回退 HTTP/2 → Cloudflare WARP
   ├─ 直连/拒绝/分流：DOMAIN / CIDR 规则、Ads、国家直连
   └─ 链式出口：OpenVPN / WireGuard / WARP-WG / Proton VPN / VPN Gate / HTTP / SOCKS5
   ▼
出口：WARP 或链式出口 → Internet

特权边界：gate-agent 接收经校验的接口、路由、DNS、防火墙、数据包环与系统代理操作；
Android 由 :vpn 进程中的 gate-android（JNI）持有 TUN 与 MASQUE 运行时。
```

### 2.2 Rust 工作区（13 个 crate）

| crate | 职责 |
| --- | --- |
| `gate-agent` | 最小权限桌面服务：只接收已校验的接口、路由、DNS、防火墙、packet-ring、系统代理操作，不依赖 WARP 注册或 MASQUE 传输 |
| `gate-android` | Android `:vpn` 进程的 JNI 边界：校验并清零 WARP 身份、持有 Tokio/MASQUE 运行时、复制 TUN fd，端点 socket 走选定非 VPN 网络 |
| `gate-core` | 平台无关核心：配置与迁移（当前 schema 30）、账号/场景、路由、诊断、探测、VPN Gate、更新、存储、链式出口编排 |
| `gate-engine` | 非特权桌面引擎控制面：版本化控制协议、序列化配置变更、仅持久化非敏感 profile 数据 |
| `gate-geo` | GeoIP/GeoSite 分类器与经校验的规则缓存（Ads、v2fly catalog），未知数据 fail-closed |
| `gate-ipc` | 版本化 protobuf 控制协议 `gate.v1` |
| `gate-macos-runtime` | macOS Network Extension 运行时与控制契约；未通过签名路由/泄漏验收前不宣称生产能力 |
| `gate-openvpn` | 内存内 OpenVPN 3 客户端，由调用方提供 TCP 流与 TUN，不直接操作系统 socket/设备 |
| `gate-platform` | 最小权限平台 Agent 契约与共享 TUN/packet-ring 抽象 |
| `gate-protocol` | MASQUE CONNECT-IP 线级原语（RFC 9484 datagram 编解码，供 H3/H2 共用） |
| `gate-transport` | MASQUE 传输与用户态代理数据面（含链式出口、TCP 代理、批量 UDP）；不做平台路由/DNS/TUN 修改 |
| `gate-update` | Windows 应用内更新交接助手（校验并应用便携包更新） |
| `gate-uninstall` | Windows 卸载确认助手（交互确认、安装状态检查与卸载流程） |

关键入口（相对 `gate-src/`）：

- `apps/gate_gui/lib/main.dart:13-61`、`lib/screens/`、`lib/widgets/`：界面。
- `apps/gate_gui/lib/services/engine_client.dart`：GUI ↔ 引擎协议客户端。
- `apps/gate_gui/lib/core/`：展示模型、用户文案、l10n（`lib/core/l10n/`）、VPN Gate 展示。
- `crates/gate-engine/src/lib.rs:1-6`、`crates/gate-core/src/lib.rs:1-26`、`crates/gate-agent/src/lib.rs:1-21`、`crates/gate-android/src/lib.rs:3-10`。
- 产品说明：`README.zh-CN.md`、`README.md`。

### 2.3 配置、本地数据与升级

- **配置 schema**：`crates/gate-core/src/config/mod.rs:45` 定义 `CURRENT_SCHEMA_VERSION = 30`；旧配置在加载时迁移，并保留迁移前备份；不读取高于当前 schema 的配置。
- **Windows 数据目录**：`%LOCALAPPDATA%\Gate\`，包含 `config.json`、`logs\`（`gui.jsonl`、`engine.jsonl` 等）、`updates\`、链式出口配置（`chain-profiles` 等）、`vpngate`、`proton-vpn`；VPN Gate 的本地 OpenVPN 资料另在 `%LOCALAPPDATA%\vpngate-auto\`（`ovpn`、`history.jsonl`、`backup`）。
- **凭据**：Windows Credential Manager；macOS Keychain；Linux Secret Service；Android Keystore。`config.json` 导出/诊断包不是完整备份，敏感凭据由系统安全存储单独保护。
- **升级兼容**：配置升级单向；大版本升级前应备份数据与凭据。卸载时可选择“同时删除本地数据”，默认不勾选；Android 卸载会清除应用私有数据与 Keystore 凭据，可先导出账号配置。
- **安装元数据**：安装目录有 `gate-install.json`、`unins000.exe/.dat`；程序文件为 1.0.91 便携包布局。

### 2.4 自动更新协议

- 清单地址：<https://dl.903333.xyz/latest.json>。
- 当前清单：`schema_version: 1`、`version: "1.0.91"`、`notes_url: "https://dl.903333.xyz/notes/1.0.91"`、`artifacts` 仅包含 Windows `x64-v2` ZIP 与 Android `arm64-v8a` APK。
- 每个 artifact 含 `platform`、`variant`、`name`、`url`、`size`、`sha256`；1.0.91 的 `url` 指向 `https://github.com/skykov/gate-dist/releases/download/v1.0.91/<asset>`，源站 `/files/<name>` 作为备用下载（允许重定向的更新主机受代码约束）。
- `Gate-Setup-<version>-x64.exe` 是 Inno Setup 手工安装器，不进入 `latest.json`；GitHub Release 页面同时提供它、ZIP、APK、清单与说明页。
- 更新由用户确认后下载，校验大小与 SHA-256；升级不强制，旧版本客户端继续按 `schema_version: 1` 读取清单，清单字段只做向后兼容的增量扩展。
- 1.0.91 修复的互斥关系：原生安装器挂起时清数据被拒绝并在面板说明原因；安装阶段拒绝退出清理/清数据并发；退出清理时取消正在进行的更新下载并复位阶段（保留已就绪安装包）。

---

## 3. 仓库结构

```text
D:\DSH_Desktop_Work\gate-src\
├─ Cargo.toml / Cargo.lock          # Rust workspace（13 个 crate），Rust 1.97.1，edition 2024
├─ README.md / README.zh-CN.md     # 产品说明
├─ LICENSE.md / SECURITY.md / CONTRIBUTING.md
├─ apps\gate_gui\                  # Flutter 应用（Android 包 id xyz.gate.vpn）
│  ├─ lib\                         # screens/services/widgets/core（l10n 21 语言）
│  ├─ android\                     # Gradle、VpnService、快捷磁贴、TV 适配
│  └─ test\                        # Dart 单元/Widget 回归
├─ crates\                         # 13 个 Rust crate（见 §2.2）
├─ tool\                           # Python 守卫、发布与池工具
│  ├─ gate_publish.py              # 生成 latest.json
│  ├─ gate_release_notes.py        # 生成 notes HTML
│  ├─ gate_verify_release.py       # 产物/清单/签名/包结构校验
│  ├─ gate_deploy_stage.py         # 生成服务器分阶段部署脚本
│  ├─ tests\                       # Python 合约与回归测试
│  └─ gate_pool\                   # pool_sync / vpn_probe / validate_pool / mirror_dispatch 等
├─ packaging\windows\gate.iss      # Inno Setup 安装器工程
├─ proto\                          # gate.v1 协议定义
├─ .github\workflows\gate-build.yml # 当前发布流水线
└─ docs\                           # 用户文档、架构/验证记录、QA 与交接文档
```

**Git 状态（文档生成时）**

- 本地分支 `gate-release` 位于 `412eb6b chore(release): bump the version to 1.0.91`；远程 `main` 同为 `412eb6b`。
- 远程同名分支 `gate-release` 停在旧提交 `eebb64d`，已过期；后续发布以 `main` 为准，不要向旧分支合并。
- 工作区未提交：`tool/gate_pool/README.md`、`tool/gate_pool/gate-pool-probe.service`、`tool/gate_pool/setup_probe_ns.sh`、`tool/tests/test_gate_pool_tooling.py`（探针持久化修复，已部署到生产），以及 `docs/PROJECT-OVERVIEW.md`、`docs/GATE-PROJECT-HANDOVER.md` 等文档改动。不要 `git reset --hard`。

---

## 4. 构建、测试与 CI

### 4.1 工具链

| 工具 | 固定/要求版本 |
| --- | --- |
| Rust | 1.97.1（所有 cargo 命令使用 `--locked`） |
| Flutter | 3.44.7，commit `84fc5cbb223bc12f83d65b647ff8a56caf779ffd` |
| Android | Java 17；SDK platform 34；build-tools 34.0.0；NDK 29.0.14206865；CMake 3.22.1 |
| Python | 3.12（本机可用 `D:\Tools\bin\python.cmd`） |
| Windows 安装器 | Inno Setup 6（`ISCC.exe`，CI 中由 Chocolatey 安装） |
| 其他 | Ruff 0.16.0、PSScriptAnalyzer 1.25.0、Buf 1.72.0、actionlint 1.7.12 等见 `CONTRIBUTING.md` |

**重要环境事实**：当前 DSH 会话本机没有 `flutter`/`dart`/`cargo`/`rustc`，Dart/Rust 完整验证在 GitHub Actions 上完成；本机可运行 Python 守卫与仓库检查。按 `CONTRIBUTING.md` 的“开发机安全”约束，普通工作机不要运行 MSI/真实安装器、真实卸载器、Windows VPN/WFP/TUN/系统代理测试；涉及特权的验收放到快照虚拟机或独立设备。

### 4.2 当前发布流水线 `.github/workflows/gate-build.yml`

触发：`workflow_dispatch`，输入 `version`（默认 `auto`，从 `Cargo.toml` 读取）和 `only`（`all|windows|android|verify|readme-assets`，默认 `all`）；推送 `v*` 标签也会触发。权限 `contents: read`。

| job | 显示名 | 运行器 | 作用 |
| --- | --- | --- | --- |
| `verify` | Regression checks | ubuntu-24.04 | 约 35 个 Python 守卫步骤（版本、品牌、工作流、更新、隐私、l10n、安装器、发布工具、池工具、CI 覆盖等）；Flutter 固定版本 + 36 个重点 Dart 测试文件（含 VPN Gate、更新、清理、诊断、导航、首页等）；定向 `flutter analyze`；Rust `gate-core` 的 `vpngate::` 与 `update::tests::redirects_are_limited_to_approved_update_hosts` 测试 |
| `windows` | Windows x64 | windows-2025 | `cargo test --locked -p gate-update`；VPN Gate underlay grace 测试；`tool/build_windows_rust_release.ps1 -Variant x64-v2`；Flutter Windows release；导入 PFX、按 `WINDOWS_SIGNER_SHA256` 校验并用自签证书签名项目 exe/dll（`wintun.dll` 保留 WireGuard 签名）；打包 `dist/Gate-<ver>-windows-x64.zip`（含 sha256）；Inno Setup 构建 `dist/Gate-Setup-<ver>-x64.exe`（含 sha256）；上传 artifact `gate-windows-x64`（30 天） |
| `android` | Android arm64-v8a | ubuntu-24.04 | Rust 1.97.1 + NDK 29.0.14206865；`tool/build_android_rust.ps1 -BuildProfile release -AbiFilter arm64-v8a`；校验 `GATE_KEYSTORE_BASE64` / `GATE_KEYSTORE_PASSWORD` / `GATE_KEY_ALIAS` 存在并用仓库发布密钥签名；`flutter build apk --release --target-platform android-arm64`；生成 `dist/gate-<ver>-android-arm64-v8a.apk`；跑 `AndroidUpdateCheckTest`、`AndroidBackupTest`；上传 artifact `gate-android-arm64-v8a`（30 天） |
| `manifest` | Collect artefacts | ubuntu-24.04 | 依赖 `verify/windows/android`；合并 artifacts 后运行 `python3 tool/gate_publish.py --dist dist --version <ver> --base-url https://dl.903333.xyz --mirror-base https://github.com/skykov/gate-dist/releases/download/v<ver> --require windows:x64-v2,android:arm64-v8a`；上传 artifact `gate-latest-json`（30 天） |
| `readme_assets` | Render README artwork | ubuntu-24.04 | 仅 `only=readme-assets` 时重绘 README 图并上传 `gate-readme-assets` |

相关密钥/变量名（仅名称，值只存于 GitHub Actions）：`WINDOWS_SIGNING_PFX_BASE64`、`WINDOWS_SIGNING_PFX_PASSWORD`、`WINDOWS_SIGNER_SHA256`、`GATE_KEYSTORE_BASE64`、`GATE_KEYSTORE_PASSWORD`、`GATE_KEY_ALIAS`。

### 4.3 常用检查命令

```powershell
# 在 D:\DSH_Desktop_Work\gate-src 下
D:\Tools\bin\python.cmd -B -m unittest discover -s tool/tests -p "test_*.py"
git diff --check

# 触发完整构建（仅完整 all 运行可作为发布来源）
gh workflow run gate-build.yml --repo skykov/gate --ref main -f version=auto -f only=all
gh run watch <RUN_ID> --repo skykov/gate
```

```powershell
# 拥有 Flutter/Rust 的环境（apps/gate_gui 下）
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
# 仓库根目录
cargo test --workspace --all-targets --locked
cargo clippy --workspace --all-targets --locked -- -D warnings
```

### 4.4 当前质量证据

| 证据 | 结果 | 位置 |
| --- | --- | --- |
| 1.0.91 完整 CI | run `51368937238` 成功：Regression checks、Windows x64、Android arm64-v8a、Collect artefacts 全部 success；Render README artwork 按设计跳过 | <https://github.com/skykov/gate/actions/runs/51368937238>；日志 `D:\DSH_Desktop_Work\_release\gate-1.0.91\ci-run-51368937238.log` |
| Flutter | 276 tests passed；`flutter analyze`：`No issues found!` | CI 日志 |
| Rust | `gate-core` 45 passed；更新重定向 1 passed | CI 日志 |
| Python 全量守卫 | `Ran 204 tests in 14.439s`，`OK`，exit 0（1.0.91 发布后复跑） | `D:\DSH_Desktop_Work\_release\gate-1.0.91\python-tests-final.log` |
| 发布产物校验 | `gate_verify_release.py`：0 failures；APK v2 签名与证书指纹、ZIP CRC/PE AMD64、安装器 PE/Inno 标记、大小与 SHA-256 均通过 | `D:\DSH_Desktop_Work\_release\gate-1.0.91\release-check.json` |
| 公网回读 | manifest 1.0.91、2 个 artifact；ZIP/APK HTTP 200 且哈希一致；说明页 200；历史版本 1.0.46–1.0.90 全 200；旧锚点 1.0.45/1.0.36/1.0.10 有效；池、geo、systemd、主机文件均通过（144 行） | `D:\DSH_Desktop_Work\_release\gate-1.0.91\public-verification.txt` |
| 本机冒烟 | 覆盖后逐文件哈希 0 不一致；`Gate.exe`（PID 5212）与 `gate-engine`（PID 40336）响应；日志显示 `2026-12-23T16:28:22Z started` 与命名管道就绪 | 见 §5.4 |

**未验证/缺口（必须如实交接）**

- 真实 VPN 连接、TUN 路由、系统权限/防火墙、系统代理在 Windows/macOS/Linux/Android 真机上的端到端验收未在本轮完成。
- Windows 安装器交互、卸载、真实安装/回滚、注册表版本同步未在真机完成（本机是便携包覆盖）。
- macOS/Linux 安装包与 Android 其他 ABI 未由当前云端流水线构建；现有历史资产与独立构建脚本未在 1.0.91 重验。
- 以上不代表已失败，只是没有本轮可复现证据；正式对外宣称前应按 `docs/qa/gate-functional-test-matrix.md` 补齐。

---

## 5. 当前版本 1.0.91 交付记录

### 5.1 发布来源（唯一）

- 源码提交：`412eb6b7966730816c30639c249e194cb30393b4`（`main`）。
- CI 运行：`51368937238`（`Gate build`，`workflow_dispatch`，`only=all`，`version=1.0.91`），2026-12-23T15:28Z–16:11Z；所有必需 job 成功。
- **不作为发布来源**：`51374969805`（分支 `build/1.0.91-20261223`，同一 SHA）只完成了 Windows 与回归检查，Android 与 Collect artefacts 被跳过；它没有生成 APK、清单或 Release 资产。线上资产哈希与时间戳证明来自 `51368937238`。
- 已取消的重复运行：`51373531686`（同一 SHA 的另一分支运行），未产出发布物。

### 5.2 1.0.91 发布资产

GitHub Release：<https://github.com/skykov/gate-dist/releases/tag/v1.0.91>（Release id `494859565`，发布于 2026-12-23T16:09:32Z）。

| 资产 | 大小（字节） | SHA-256 |
| --- | ---: | --- |
| `Gate-1.0.91-windows-x64.zip`（便携更新包） | 30,038,333 | `a55864383f392aef207c749f8e53c772738df336e2943279aa08a17f7d694448` |
| `Gate-Setup-1.0.91-x64.exe`（Inno Setup 安装器） | 21,366,211 | `ae17a86963c396a6b10ad68b56e55206be693a5ad0a1c659af2a8f92c9a8f128` |
| `gate-1.0.91-android-arm64-v8a.apk` | 20,984,808 | `2c7cf18d0380fe71e8d14c94880dee81bf290a2f26c25fb54fc86c81b3d86dda` |
| `latest.json` | 792 | `7237c4f269111f84732f4506dcde127e440240fbf46df76937bc15e503e0c805` |
| `notes-1.0.91.html` | 3,386 | `d4817ac52456a449c567cf26a2a5360748c571293324eb002bb731cd3d4d1b35` |

- 线上清单：<https://dl.903333.xyz/latest.json>；说明页：<https://dl.903333.xyz/notes/1.0.91/>。
- APK v2 签名证书：subject `C=CN,O=Gate,CN=Gate Release`，SHA-256 `d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3`。
- Windows `Setup` 安装器来自 `packaging/windows/gate.iss`（AppId `{6C1A9D74-2B85-4E31-9F0C-3A5D8E7B41C2}`，`DefaultDirName={autopf}\Gate`，`PrivilegesRequired=admin`，`UsePreviousAppDir=yes`，`CloseApplications=yes`）；不是 MSI。
- 发布目录：`D:\DSH_Desktop_Work\_release\gate-1.0.91\`；CI 产物：`D:\DSH_Desktop_Work\_artifacts\51368937238\`。
- 生产部署：`/tmp/gate-final-51368937238` 暂存并校验；备份 `/srv/gate-backups/gate-1.0.91-before-51368937238`（仅旧 `latest.json` 与 `notes/index.html` 的轻量备份，因当时磁盘余量采用增量写入）；部署后 `gate-dist.service` active。

### 5.3 1.0.91 相对 1.0.90 的主要改动

- 修复“更新安装 / 清空数据 / 退出清理”竞态：原生安装器挂起时拒绝清数据并返回 `false`，清数据面板显示明确原因；安装阶段拒绝退出清理并发操作。
- 退出清理 `_disconnectForExit()` 时取消正在进行的更新下载、递增操作代际并把 `downloading`/`verifying` 复位为 `idle`，同时保留已 `ready` 的安装包。
- 21 个语言目录补齐 `SYSTEM_PROXY_APPLY_FAILED` 失败文案与通用兜底。
- 新增 Dart 回归/Widget 测试、`tool/tests/test_gate_clear_install_feedback.py`、`tool/tests/test_gate_update_exit_race.py`，并接入 CI。
- CI 编译修复：`clear_data_panel.dart` 补充 `app_models.dart` 导入；退出清理状态复位逻辑补齐。

### 5.4 本机安装现状

| 项 | 值 |
| --- | --- |
| 安装目录 | `D:\Program Files\Gate` |
| 当前程序文件 | 1.0.91（`Gate.exe` FileVersion/ProductVersion `1.0.91+91`，`data/app.so` 匹配新包，296 个文件逐项哈希一致） |
| 覆盖前备份 | `D:\DSH_Desktop_Work\_backups\Gate-1.0.90-install-before-1.0.91.zip`（31,153,991 字节） |
| 保留的安装元数据 | `gate-install.json`、`unins000.exe`、`unins000.dat` |
| 卸载登记 | `DisplayVersion` 仍为 `1.0.90`（未以管理员重跑安装器刷新注册表；程序文件已是 1.0.91，不影响运行） |
| 进程/日志 | 发布日启动后 `Gate.exe` PID 5212、`gate-engine` PID 40336 均 Responding；`gui.jsonl` 记录 `2026-12-23T16:28:22Z started` |
| 系统服务 | 查询时 `GateAgent` 服务为 Stopped；应用运行在用户态引擎 |
| 同步登记项的方法 | 用管理员权限运行 `Gate-Setup-1.0.91-x64.exe` 覆盖安装（`UsePreviousAppDir=yes` 保留数据与路径），再确认卸载项版本 |

> 不要通过删除 `%LOCALAPPDATA%\Gate` 来“解决版本号问题”；用户数据与凭据保留，升级前请另行备份。安装器默认保留数据，删除数据需明确勾选。

---

## 6. 发布流程（Runbook）

### 6.1 版本号同步

1.0.91 的版本提交（`412eb6b`）共改 25 个文件，无专用版本脚本；按同样范围同步：

- `Cargo.toml` 的 workspace 版本；
- `Cargo.lock` 中 13 个 `gate-*` 包版本；
- `apps/gate_gui/pubspec.yaml` 的 `version: x.y.z+build`；
- `apps/gate_gui/lib/core/l10n/*.dart` 全部 21 个语言的 `'app_version': 'Gate x.y.z'`；
- `tool/gate_publish.py` 中的示例版本（3 处）。

守卫：`tool/tests/test_version_bump_collateral.py`（不得把依赖版本钉在应用版本上）、`tool/tests/test_gate_workflow_version.py`（Cargo 为唯一版本来源）。

### 6.2 标准发布步骤

1. 从最新 `main` 切分支完成改动与评审；本地跑 Python 守卫、`git diff --check`，具备环境时跑 Flutter/Rust 全量检查。
2. 按 §6.1 更新版本并提交到 `main`。
3. 触发完整构建并等待所有必需 job 成功：
   `gh workflow run gate-build.yml --repo skykov/gate --ref main -f version=auto -f only=all`
4. 只接受 `verify`、`windows`、`android`、`manifest(Collect artefacts)` 全绿的运行；下载 `gate-windows-x64`、`gate-android-arm64-v8a`、`gate-latest-json` 三个 artifact。
5. 在本地发布目录整理产物：ZIP（含 `.sha256`）、APK（含 sha 文件）、Setup EXE（含 `.sha256`）、官方 `latest.json`、说明页 HTML。可用 `tool/gate_publish.py` 复核清单、用 `tool/gate_release_notes.py` 生成说明页（需 `--highlights` 文案）。
6. 运行 `tool/gate_verify_release.py --artifacts <目录> --version <版本> --out release-check.json`，要求 `failures` 为空；核对 `latest.json` 的 version、size、sha256 与官方 CI 清单一致。
7. 在 `skykov/gate-dist` 创建新 Release（标签 `v<version>`，标题 `Gate <version>`，正文指向 `https://dl.903333.xyz/notes/<version>`），上传 5 个资产：ZIP、APK、Setup EXE、`latest.json`、`notes-<version>.html`。永不修改或删除旧 Release 与旧标签。
8. 部署到生产源站：暂存到 `/tmp/gate-final-<run>` 并校验清单/哈希 → 备份当前 `latest.json` 与 `notes/index.html` 到 `/srv/gate-backups/gate-<version>-before-<run>` → 仅复制新版本不可变文件到 `/srv/gate-dist/files/` 与 `/srv/gate-dist/notes/<version>/index.html` → 原子替换 `latest.json` 与 `notes/index.html` → 修正属主 `www-data` → 确认 `gate-dist.service` active 与主机文件哈希。
   - 标准辅助：`tool/gate_deploy_stage.py` 生成服务器端部署脚本（含完整备份、哈希校验、失败回滚）；1.0.91 因低磁盘采用同逻辑轻量脚本，只备份两份可变索引。
9. 公网复核（必须）：访问 `https://dl.903333.xyz/latest.json` 核对版本与 URL；下载 ZIP/APK 核对 HTTP 200、大小、SHA-256 与主机文件一致；核对 `/notes/<version>/` 与说明内容；抽查上一版本与更早锚点版本（如 1.0.45/1.0.36/1.0.10）仍可下载；核对 `gate-dist.service` 与备份目录；把 run id、commit、资产哈希、备份路径写入发布记录。
10. 记录：发布历史写在 `docs/HANDOVER.md`（已补写 1.0.91 条目）；完整交接更新至本文件。

### 6.3 发布兼容性铁律

- 每个已发布版本永久可用：`files/Gate-<version>-windows-x64.zip`、`files/gate-<version>-android-arm64-v8a.apk`、`files/Gate-Setup-<version>-x64.exe` 只增不改；`notes/<version>/index.html` 永久保留；只推进 `notes/index.html` 与 `latest.json`。
- 部署前必须备份两份可变文件到 `/srv/gate-backups/gate-<version>-before-<run>/`；失败时用备份恢复索引即可回滚（旧包仍在 `files/`）。
- `latest.json` 必须保持 `schema_version: 1`，已有字段类型与语义不变，只做向后兼容增量扩展；不得强制更新。
- 产物清单 `url` 指向 GitHub Release 是正式形态，源站 `/files/<name>` 为备用；不要按“必须全走 dl 域名”的旧想法重写清单。
- 1.0.91 清单的 `notes_url` 为 `https://dl.903333.xyz/notes/1.0.91`；请求 `/notes/1.0.91` 会 301 到带斜杠目录。
- 低磁盘时不要做整目录复制备份；只做增量与两份索引备份，并清理 `/tmp/gate-final-*` 旧暂存（需确认无回滚依赖）。

### 6.4 发布工具速查

| 工具 | 作用 |
| --- | --- |
| `tool/gate_publish.py` | 扫描 dist，把 APK 归类为 `android arm64-v8a`、ZIP/EXE 归类为 `windows x64-v2`，跳过卸载/符号/json/sha256 等；输出 `latest.json`（可指定 base/mirror URL） |
| `tool/gate_release_notes.py` | 由产物、版本、`--highlights` 生成中文说明 HTML，包含真实大小、哈希、下载链接 |
| `tool/gate_verify_release.py` | 校验清单大小/哈希、ZIP CRC 与 PE AMD64、APK v2 签名与固定发布证书、内容摘要、关键条目、安装器 PE/Inno 标记 |
| `tool/gate_deploy_stage.py` | 生成带完整备份、哈希校验、回滚与 `publication.json` 的服务器部署脚本 |

---

## 7. 生产服务端与分发

### 7.1 访问与目录

- SSH：`ssh -i D:\DSH_Desktop_Work\_tmp\gate_id ubuntu@168.107.49.56`；`ubuntu` 可 `sudo -n`。
- `/srv/gate-dist/`：`latest.json`、`files/`（永久历史资产）、`notes/`（各版本说明目录 + 根 `index.html`）、`content/`、`geo/`（Geo 数据）、`vpngate/`（按 `data_commit` 的池快照）、`health.txt`。
- `/opt/gate-dist/serve.py`：静态服务（`gate-dist.service`，User/Group `www-data`，本机 8766，公网经 `https://dl.903333.xyz`，动态内容 no-store；`/files/*` 与配置快照长缓存）。
- `/opt/gate-pool/`：`pool_sync.py`、`vpn_probe.py`、`validate_pool.py`、`mirror_dispatch.py`、`setup_probe_ns.sh`。
- `/var/lib/gate-pool/`：`nodes.json`（约 394 KB）、`vpn-probes.json`（约 772 KB，root 所有；测完逐节点原子写入）。
- `/srv/gate-backups/`：发布前备份（含 `gate-1.0.86` 至 `gate-1.0.91-before-51368937238`）与本次池修复的 `gate-pool-probe.service-20261223T172418Z.bak`、`setup_probe_ns.sh-20261223T172813Z.bak`。
- 证书/令牌：`/etc/gate-pool-mirror.token`（root 0600，用于派发镜像 Actions，不入库）。

### 7.2 服务与定时器

| 单元 | 计划/状态 | 作用 |
| --- | --- | --- |
| `gate-dist.service` | active（2026-12-24 复核） | 静态分发；`ProtectSystem=strict`、`ProtectHome=true`、`PrivateTmp=true`、`ReadOnlyPaths=/srv/gate-dist` |
| `gate-pool.service` | active；`gate-pool.timer` 每 10 分钟 `*:0/10`，随机延迟 30s | 拉取 VPN Gate 源、生成/校验快照到 `/srv/gate-dist/vpngate` |
| `gate-pool-probe.service` | active；`gate-pool-probe.timer` 每 10 分钟 `*:05/10`，随机延迟 60s | 4 个网络命名空间内做 OpenVPN+HTTPS 探测，写 `vpn-probes.json` |
| `gate-geo-refresh.timer` | active；每天 00/06/12/18 时 `:17` | 校验并原子刷新 `cn.dat`/`geoip.dat`/`dlc.dat` |
| `gate-pool-mirror.timer` | active；每 10 分钟 `*:2/10` | 根据快照 `data_commit` 派发 `skykov/gate-pool` 同步 |

**探针命名空间持久化（2026-12-23 已上线）**

- 问题：服务器重启后 `gateprobe..gateprobe3` 四个 netns 消失，计时器每轮失败 `no probe namespace is available (need gateprobe)`；此前只能人工执行脚本。
- 修复：`gate-pool-probe.service` 的 `[Service]` 在 `User=root` 后增加四个 `ExecStartPre=/opt/gate-pool/setup_probe_ns.sh <ns>`（gateprobe、gateprobe1、gateprobe2、gateprobe3）。每次启动前检查命名空间确实存在，并自动重建缺失/半创建的 veth 对；已存在的命名空间保持不动。
- 实测：删除全部 4 个 netns 后手动启动服务，17:28:17–17:35:08Z 退出码 0，4 个命名空间全部重建，98 个节点探测、2189 条结果写入；紧接着计时器在 17:35:48–17:42:14Z 再跑一轮，99 个节点、2189 条结果、exit 0。脚本/unit 与本地文件哈希一致。
- 注意：`setup_probe_ns.sh` 首次修复测试时暴露出半创建 veth 的错误（`Cannot find device "vg1"`），现版本已通过删除重建 veth 对修复，不要改回只判断 `ip netns list`。

### 7.3 常用只读检查

```bash
# 公网
curl -fsS https://dl.903333.xyz/latest.json
curl -fsSI https://dl.903333.xyz/files/Gate-1.0.91-windows-x64.zip

# 服务器（键路径按本机 Windows）
ssh -i D:\DSH_Desktop_Work\_tmp\gate_id ubuntu@168.107.49.56
systemctl is-active gate-dist.service gate-pool.timer gate-pool-probe.timer gate-geo-refresh.timer gate-pool-mirror.timer
systemctl list-timers --all --no-pager | grep gate-
journalctl -u gate-pool-probe -n 80 --no-pager
journalctl -u gate-pool -n 80 --no-pager
sudo -n systemctl start gate-pool-probe.service   # 手动验证（会实际探测）
sudo -n /usr/bin/python3 /opt/gate-pool/validate_pool.py /srv/gate-dist/vpngate
```

---

## 8. VPN Gate 目录、池与探测

### 8.1 数据流

```text
https://www.vpngate.net/api/iphone/（公开目录 API）
        │ gate-pool.timer（每 10 分钟 :00，随机延迟 ≤30s）
        ▼
pool_sync.py → /var/lib/gate-pool/nodes.json → 快照/校验 → /srv/gate-dist/vpngate/<data_commit>/pool/
        │                               └─ 更新 /srv/gate-dist/vpngate/pool/latest.json（index）
        │ gate-pool-probe.timer（每 10 分钟 :05，随机延迟 ≤60s）
        ▼
4 个 netns（gateprobe..3）内 OpenVPN + HTTPS(1.1.1.1) 探测 → vpn-probes.json（逐节点原子写）
        │ 下一轮 pool_sync 按 config_sha256/protocol 命中并附加 vpn_probe
        ▼
/ pool/servers.json、pool/countries.json（客户端读取）
        │ gate-pool-mirror.timer（每 10 分钟 :2）
        ▼
skykov/gate-pool 的 pool-<commit> 标签 / GitHub Actions 同步 → jsDelivr 回退
```

### 8.2 数据语义与客户端显示

- 池快照按 `data_commit` 固定，保留最新 6 个；索引只列 `pool/servers.json` 与 `pool/countries.json`，避免超过客户端 64 KiB 索引上限（单个配置不入索引）。
- 客户端先读源站固定提交地址，再降级到 5 个 jsDelivr host（带校验）；无版本分支仅在摘要匹配时使用。
- 探测成功的远程结果超过 15 分钟会被客户端视为过期，因此活跃节点应每 10 分钟刷新。
- **只有 `present_in_latest_source = true` 的节点会被反复探测**（当前约 99 个，均处于源目录中）。暂不在最新源目录里的历史节点仍保留在池中，但其 `vpn_probe` 是冻结的旧结果（客户端会显示“已下架/冻结”类标签并按旧时间计算年龄），不应当成“刚刚验证”。抽样（2026-12-23 16:45Z）：总数 508（393 verified/115 failed），其中仅 99 个 present；其余 409 个为历史节点；池总数与状态随时间在约 500 左右波动。
- 保留策略：下线节点保留 2 天（收藏夹仍可连）；从未通过隧道测试的下线节点 6 小时后删除。
- 探测阶段与结果：只测源目录中可探测节点，`MAX_SWEEP=200`，按最久未测优先；4 个命名空间并行，最近每轮 99 个节点约 6–7 分钟；每测完一个即写 `vpn-probes.json`；`TimeoutStartSec=1800`。
- 探针命令约定：**不要加 `--auth-user-pass`**（会导致原本可连节点被判 AUTH_FAILED）；**不要 `pkill -x openvpn`**（四个命名空间共用 PID 命名空间，会误杀全部 worker，历史曾因此导致 52 个已通过节点变 failed）；只结束自己启动的 Popen。
- 时序注意：`gate-pool.service` 在 `:00/:10` 取数，而探测在 `:05` 开始并持续约 6–7 分钟，所以刚测完的一批结果可能到下一个 10 分钟快照才发布，属正常延迟，不是丢失。若看到刚测完的节点未更新，等下一轮或手动检查 `nodes.json` 时间。
- 状态字段抽样：`vpn_probe` 含 `status`（verified/failed）、`stage`（如 connected）、`protocol`、`config_sha256`、`probe_source: render_warp`、`checked_at`、`last_success_at`、`https_ms`。

### 8.3 池工具与文件

| 路径 | 说明 |
| --- | --- |
| `tool/gate_pool/pool_sync.py` | 抓取源目录、合并探测结果、生成快照与索引 |
| `tool/gate_pool/vpn_probe.py` | 在 netns 中跑 OpenVPN，HTTPS 检查，原子写结果 |
| `tool/gate_pool/validate_pool.py` | 校验池输出（`ExecStartPost` 调用） |
| `tool/gate_pool/setup_probe_ns.sh` | 创建/修复 4 个探针命名空间（veth、子网、MASQUERADE、转发规则） |
| `tool/gate_pool/mirror_dispatch.py` | 发现新 `data_commit` 时派发 `skykov/gate-pool` 的 `sync.yml` |
| `tool/gate_pool/gate-pool*.service` / `*.timer` | 服务端 unit 模板（与生产部署一致） |
| `tool/tests/test_gate_pool_tooling.py` | 池工具/服务/保留策略/镜像派发契约测试（11 项） |

### 8.4 当前未提交修复（已上线）

生产已部署的 4 个文件与本地一致（unit SHA-256 `4a1ebbd7eb77f6a99106a9d472658a9466f67a96d5ee1908eb3df745ab08bf2e`，脚本 `e7a5ee0e34d1a9fadb7b7b26952100338bfeabe58b3003295918852207a544a2`）：

- `tool/gate_pool/gate-pool-probe.service`：四个 `ExecStartPre`。
- `tool/gate_pool/setup_probe_ns.sh`：存在性校验 + 半创建 veth 修复。
- `tool/gate_pool/README.md`：说明自动重建与手动修复差异。
- `tool/tests/test_gate_pool_tooling.py`：新增 4 条 unit 断言与脚本行为断言。

本地验证：Python 全量 204 tests OK（5.610s），池工具 11 tests OK，`git diff --check` 干净。**待办：评审后提交到仓库并推送。**

---

## 9. 权限、密钥与安全

- GitHub 账号 `skykov` 拥有 `skykov/gate`、`skykov/gate-dist`、`skykov/gate-pool`；本机 `gh` 已登录且具备 repo/workflow 权限。
- 服务器 SSH 私钥 `D:\DSH_Desktop_Work\_tmp\gate_id`；部署依赖 `ubuntu` 的免密 sudo。私钥不要写入仓库或发给外部。
- 仓库发布密钥/变量（仅存在 GitHub Actions）：Windows 签名 PFX（`WINDOWS_SIGNING_PFX_BASE64` / `WINDOWS_SIGNING_PFX_PASSWORD`）、`WINDOWS_SIGNER_SHA256`；Android keystore（`GATE_KEYSTORE_BASE64` / `GATE_KEYSTORE_PASSWORD` / `GATE_KEY_ALIAS`）。轮换或丢失会破坏应用内更新/覆盖安装（Android 更换签名必须卸载重装并丢数据，务必保留原 keystore）。
- Windows 程序使用自签签名身份并在运行时校验 Agent 签名指纹；APK 使用固定发布证书（SHA-256 见 §5.2）。
- 用户数据安全：凭据仅存 OS 安全存储；诊断导出与日志脱敏；无遥测。漏洞通过 GitHub Security Advisories 私下报告（见 `SECURITY.md`），不要公开 issue 贴密钥、配置或完整日志。

---

## 10. 文档地图与权威顺序

| 文档 | 用途 | 现状提示 |
| --- | --- | --- |
| **本文 `docs/GATE-PROJECT-HANDOVER.md`** | 完整对接、当前状态、发布与运维 | **当前权威入口（2026-12-24）** |
| [`docs/PROJECT-OVERVIEW.md`](PROJECT-OVERVIEW.md) | 精简项目总览 | 已修正明显事实错误；细节以本文为准 |
| [`docs/HANDOVER.md`](HANDOVER.md) | 逐版本维护记录 | 最新条目为 1.0.91（已补写） |
| [`docs/HANDOVER-2026-12-23.md`](HANDOVER-2026-12-23.md) | 2026-12-23 的阶段性交接 | 历史快照，含当时未发布状态，不要当现状 |
| [`docs/RELEASE_COMPATIBILITY.md`](RELEASE_COMPATIBILITY.md) | 发布兼容性规则 | 有效，必须遵守 |
| [`docs/POOL-OPERATIONS.md`](POOL-OPERATIONS.md) | 池与探针运维 | 主要有效；命名空间现由 unit 每次自动重建 |
| [`docs/qa/gate-functional-test-matrix.md`](qa/gate-functional-test-matrix.md) | 功能/平台/边界测试矩阵 | 用于补齐未验证项 |
| [`docs/qa/gate-test-results.md`](qa/gate-test-results.md) | 本机与 CI 测试结果 | 记录日期前有效 |
| [`docs/qa/acceptance-receipt-2026-12-23.md`](qa/acceptance-receipt-2026-12-23.md) | 12-23 验证回执 | 不含 1.0.91 发布验收，1.0.91 见本文 |
| [`CONTRIBUTING.md`](../CONTRIBUTING.md) / [`SECURITY.md`](../SECURITY.md) | 贡献与安全流程 | 工具链与漏洞报告入口 |
| `README.md` / `README.zh-CN.md` | 用户安装与功能说明 | 功能描述主入口；发布细节以本文为准 |

历史文档中部分表述（旧发布流程 `docs/RELEASE.md`、旧进度 `docs/IMPLEMENTATION.md`）早于 1.0.x 现状；执行前以当前代码、`gate-build.yml` 与线上实测为准。

---

## 11. 常见故障与处置

| 现象 | 检查 | 处置 |
| --- | --- | --- |
| 客户端提示有新版本但下载失败 | `curl -I https://github.com/skykov/gate-dist/releases/download/v1.0.91/...`，同时检查 `https://dl.903333.xyz/files/<name>`；核对 latest.json 大小/哈希 | GitHub 资产是首选；源站 `/files/` 兜底仍应保留。不要修改 manifest 指向不可用地址 |
| `/latest.json` 版本不对或损坏 | `curl -fsS https://dl.903333.xyz/latest.json`；`jq` 校验 | 从 `/srv/gate-backups/gate-1.0.91-before-51368937238` 恢复 `latest.json` 与 `notes/index.html`；旧资产未受影响 |
| 探针每轮报 `no probe namespace is available` | `systemctl cat gate-pool-probe.service | grep ExecStartPre`；`ip netns list` | 应自动重建；检查 `/opt/gate-pool/setup_probe_ns.sh` 权限/哈希与 unit 是否仍为部署版本；`journalctl -u gate-pool-probe` |
| 探针一轮跑不完/结果很旧 | `journalctl -u gate-pool-probe`、`/var/lib/gate-pool/vpn-probes.json` 时间 | 正常 99 个约 6–7 分钟；若源节点增多可能超出；检查服务是否被重启、VPS 负载、是否误用 pkill |
| 池里大量节点显示过期 | 看 `present_in_latest_source` 与 `checked_at` | 历史节点结果冻结是设计；只有活跃节点被探测；等下一轮 sync 合入最新结果 |
| 池镜像/客户端回退异常 | `systemctl status gate-pool-mirror.timer`，查看 `/srv/gate-dist/vpngate/pool/latest.json` 的 `data_commit` 与镜像标签 `pool-<commit>` | 检查 `mirror_dispatch.py` 日志与 `/etc/gate-pool-mirror.token` 权限；写操作需确认 |
| 构建 Android 被跳过或没有 manifest | `gh run view <id> --json jobs` | 只有 `only=all` 且 `verify/windows/android/manifest` 全部 success 的 run 才能发布；重跑完整构建 |
| 安装器报错/更新后版本号仍是旧值 | 查看 `%LOCALAPPDATA%\Gate\logs\`；检查安装目录 `gate-install.json` 与卸载登记 | 本机当前为便携覆盖导致登记未刷新；以管理员运行 Setup 覆盖安装并复验；保留用户数据 |
| 本机没有 Rust/Flutter 工具链 | `where.exe flutter` / `cargo --version` | 使用 GitHub Actions 跑完整验证；本地只跑 Python 守卫与 `git diff --check` |

---

## 12. 交接清单与下一步优先级

### 12.1 接手第一天

1. 读本文与 `docs/RELEASE_COMPATIBILITY.md`；检查 `git status --short`，确认 4 个池修复文件与文档改动，不要回退。
2. 检查线上 `latest.json`、Release 资产与服务器服务/timers；`curl -fsS https://dl.903333.xyz/latest.json`。
3. 复核并提交池修复（4 个文件）与文档修正；推送前按团队流程记录。
4. 同步 `docs/PROJECT-OVERVIEW.md`、`docs/qa/acceptance-receipt-2026-12-23.md` 等文档的历史状态说明（`docs/HANDOVER.md` 的 1.0.91 条目已补写）。
5. 验证服务器重启后的探针自愈（需要维护窗口；当前已通过删除 netns 模拟验证，真正重启一次更有把握）。
6. 安排未完成验收：Windows 交互安装/卸载/升级、真机 VPN/TUN、Android 设备与 TV、macOS/Linux 构建和签名。

### 12.2 待办（按优先级）

- **P0（交接前）**：提交已部署的探针持久化修复和文档；确认工作区不丢失改动。
- **P0**：确认生产服务器磁盘与备份增长（`/srv/gate-backups`、`/srv/gate-dist/files` 永久累积）；低磁盘时采用轻量备份并保留回滚所需最少文件。
- **P1**：补齐 1.0.91 正式真机验收证据（至少 Windows 安装/卸载 + 真实连接；Android 安装升级；如对外宣称 macOS/Linux 则分别验收）。
- **P1**：重跑一次正式 `Gate-Setup-1.0.91-x64.exe` 安装，刷新本机卸载登记版本并验证升级/卸载保留数据。
- **P1**：建立外部可用性监控（`latest.json` 版本、Release 资产、notes 页面、池时间戳与服务状态）与告警。
- **P2**：清理/归档旧文档中与现状不一致的段落；将 1.0.91 运维用的临时脚本纳入 `tool/` 或正式部署脚本。
- **P2**：轮换或托管检查发布密钥备份（丢失 Android keystore 或 Windows 签名身份会影响更新链路）。

### 12.3 不要做

- 不要删除、改写 `skykov/gate-dist` 旧 Release 或 `/srv/gate-dist/files`、`notes/<version>/` 历史文件；不要移动/重用已发布标签。
- 不要把只含 Windows 的构建 run 当成完整发布来源；不要在没有 `latest.json` 官方 CI 产物时手工改哈希。
- 不要批量删除 `/srv/gate-backups` 中的历史发布备份；探针命名空间修复的两份 `.bak` 也先保留。
- 不要运行 `pkill -x openvpn` 清理探针；不要给探针加 `--auth-user-pass`。
- 不要在普通工作机执行真实安装/卸载/系统网络变更类测试。
- 不要 `git reset --hard` 或覆盖当前未提交的池修复。

---

## 13. 关键路径与链接

| 类型 | 路径/URL |
| --- | --- |
| 源码仓库 | <https://github.com/skykov/gate> |
| 发布仓库 | <https://github.com/skykov/gate-dist>；当前 <https://github.com/skykov/gate-dist/releases/tag/v1.0.91> |
| 池数据仓库 | <https://github.com/skykov/gate-pool> |
| 更新清单 | <https://dl.903333.xyz/latest.json> |
| 1.0.91 说明页 | <https://dl.903333.xyz/notes/1.0.91/> |
| 池索引 | <https://dl.903333.xyz/vpngate/pool/latest.json> |
| 1.0.91 CI | <https://github.com/skykov/gate/actions/runs/51368937238> |
| 发布产物目录 | `D:\DSH_Desktop_Work\_release\gate-1.0.91\` |
| CI 产物目录 | `D:\DSH_Desktop_Work\_artifacts\51368937238\` |
| 发布前安装备份 | `D:\DSH_Desktop_Work\_backups\Gate-1.0.90-install-before-1.0.91.zip` |
| 生产 SSH 密钥 | `D:\DSH_Desktop_Work\_tmp\gate_id`（不是仓库文件） |
| 生产服务器 | `ubuntu@168.107.49.56`；`/srv/gate-dist`；`/srv/gate-backups` |
| 发布前备份（本次） | `/srv/gate-backups/gate-1.0.91-before-51368937238` |
| 探针修复备份 | `/srv/gate-backups/gate-pool-probe.service-20261223T172418Z.bak`、`/srv/gate-backups/setup_probe_ns.sh-20261223T172813Z.bak` |

---

*本文记录截至 2026-12-24 的 Gate 项目完整状态；发布、部署或架构变更后请同步更新本文件与 `docs/HANDOVER.md`。*
