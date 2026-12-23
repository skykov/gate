# Gate 功能测试矩阵

- 基线：`gate-release` / `462c19d4a3d15d9bae025fe27435181bb4bf097b`，版本 1.0.90（`Cargo.toml:42`）。
- 本文件依据当前工作树源码、`README.md`、CI 工作流和测试文件命名整理。**文件存在或测试名出现不等于已执行通过**。
- 源码规模快照：`apps/gate_gui/test/` 下 162 个 `*_test.dart` 文件、约 1466 处 `test(`/`testWidgets(` 调用；`crates/` 下 13 个成员 crate 共约 3120 处 `#[test]`/`#[tokio::test]` 属性；`tool/tests/` 下 48 个 Python 测试文件共 204 项，已实际运行通过。这些是源码盘点数字，不是完整通过测试数。
- 计划：[`docs/superpowers/plans/2026-12-22-gate-full-qa.md`](../superpowers/plans/2026-12-22-gate-full-qa.md)；结果：[`gate-test-results.md`](gate-test-results.md)；设计：[`docs/superpowers/specs/2026-12-22-gate-full-qa-design.md`](../superpowers/specs/2026-12-22-gate-full-qa-design.md)。

## 状态口径

| 状态 | 含义 |
| --- | --- |
| PASS | 本次在现有环境运行命令，实际输出通过。 |
| FAIL | 本次运行失败，附命令和首个可定位错误。 |
| NOT RUN | 有测试入口，但本轮未执行（本机缺 Flutter/Dart 或 Rust 工具链，或该检查需另行触发 CI）。 |
| BLOCKED | 需要真实平台、设备、管理员权限或网络行为；本机静态/模拟证据不能替代。 |
| NOT COVERED | 源码扫描未找到针对该行为/边界的自动化测试，或仅间接覆盖。 |

本机仅 Python 合约/工具守卫套件实际通过；本表中所有 Dart/Rust/CI/实机行均为 **NOT RUN** 或 **BLOCKED**。

## 核心功能矩阵

`现有测试/命令` 列指仓库中已经存在的自动化入口（仅当本机有对应工具链时才可执行）；`本机状态` 是本轮实际结果，不是对测试是否存在或源码正确性的判断。

| 领域 | 平台 | 用户可见功能 / 测试场景 | 现有测试文件 / CI 命令 | 环境依赖 | 本机状态 | 证据 / 缺口 |
| --- | --- | --- | --- | --- | --- | --- |
| 首启引导 | Windows/macOS/Linux/Android | 首启权限/条款、注册或导入、恢复被中断的引导、设置完成后进入主界面 | `onboarding_client_test.dart`、`onboarding_state_test.dart`、`onboarding_recovery_ui_test.dart`、`setup_handoff_test.dart`、`onboarding_golden_test.dart`；`flutter test --no-pub` | Flutter 3.44.7、依赖、各平台原生权限 | NOT RUN（缺 Flutter） | `README.md:169-173`。缺全新安装包真实首启、管理员服务安装和系统权限授予实机证据。 |
| 账户与身份 | 全平台（凭据库按平台） | Consumer/Zero Trust 账户增删改、注册/登录/TOTP、公钥校验、config 导入导出、备份与恢复 | `identity_*`（约 44 项）、`accounts_navigation_test.dart`、`audit_accounts_test.dart`、`backup_test.dart`、`onboarding_client_test.dart`；`gate-core` Rust 测试 | Flutter、Rust、系统凭据库、真实/模拟服务 | NOT RUN（缺 Flutter/Rust） | `README.md:194-195`。缺真实注册/TOTP、Windows Credential Manager/macOS Keychain/Linux Secret Service/Android Keystore 读写与明文导出文件权限实机证据。 |
| 连接与恢复 | 全平台 | 连接/断开、取消/超时、断线重连、Kill Switch、LAN、连接后 IP/地区、恢复操作、退出清理 | `audit_connection_test.dart`、`connection_recovery_controls_test.dart`、`connection_notice_test.dart`、`home_recovery_actions_test.dart`、`connection_recovery_controls_test.dart`、`desktop_visibility_test.dart`；Rust `gate-engine`/`gate-agent` 测试 | Flutter、Rust、网络/系统权限 | NOT RUN（缺 Flutter/Rust） | `README.md:171-182,205-206`。缺真实握手、拔网/切 Wi-Fi/休眠唤醒、IPv6-only 与并发重复点击、Kill Switch 泄漏测试。 |
| 传输与性能 | 全平台 | H3→H2 回退、IPv4/IPv6 端点、MASQUE 多路复用 1–8、拥塞控制、L4 代理、UDP 批处理/offload/缓冲 | `congestion_control_test.dart`、`l4_mode_test.dart`、`l4_performance_test.dart`、`quic_policy_test.dart`、`transport_performance_test.dart`；`cargo test --workspace --all-targets --locked` | Flutter、Rust 1.97.1、真实网络 | NOT RUN（缺 Flutter/Rust） | `README.md:186-190,283-307`。Rust 传输 crate 有约 1185 个静态测试属性，但未执行；缺真实吞吐/丢包/高延迟、offload 生效、L4 下 UDP 不转发提示与 IPv6 网络验证。 |
| 输出与系统代理 | Windows/macOS/Linux/Android | TUN/VPN、SOCKS5、HTTP 代理并行共享连接、本地认证、系统代理指向 HTTP 代理、端口/地址应用与失败反馈 | `local_proxy_outputs_test.dart`、`proxy_dns_compatibility_test.dart`、`network_settings_test.dart`、`network_settings_receipts_test.dart`、`method_channel_engine_client_test.dart`；Python 网络保存/存储守卫 | Flutter、Rust、系统代理/TUN 权限 | NOT RUN（Flutter/Rust）；Python 子集已通过 | `README.md:70,171-182,226`。缺系统代理写入/恢复、端口占用/权限失败、SOCKS/HTTP 客户端真实连通、与其它 VPN 共存验证。 |
| 路由、广告与地区分流 | 全平台（Android 逐应用另测） | 域名/CIDR DIRECT/REJECT/PROXY、规则冲突、运行中应用新流、Ads 规则、按国家直连 | `bypass_settings_test.dart`、`bypass_targets_test.dart`、`ads_rules_test.dart`、`routing_settings_test.dart`、`bypass_targets_test.dart`；Rust `gate-core`/`gate-geo` 测试；`gate-android` 测试 | Flutter、Rust、真实 DNS/流量 | NOT RUN（缺 Flutter/Rust） | `README.md:203-209`。缺规则命中抓包、已有 TCP/CONNECT/UDP 流保持、Ads 下载/过期/离线、GeoIP 数据损坏/缺失实网验证。 |
| DNS | 全平台 | WARP DNS Plain/DoH/DoT；直连规则当前网络 DNS/DoH/DoT；链式 DNS 策略；UDP/53→TCP；失败不回退明文 | `direct_dns_editor_test.dart`、`doh_url_editor_test.dart`、`warp_dns_editor_test.dart`、`chain_dns_transition_test.dart`、`proxy_dns_compatibility_test.dart`；Rust 核心/引擎测试 | Flutter、Rust、真实网络 | NOT RUN（缺 Flutter/Rust） | `README.md:73,209,241,256-261`。缺真实 DoH/DoT 抓包、失败不回退明文、TCP DNS、不同网络下 Current network DNS 验证。 |
| 链式代理（含 VPN Gate） | 全平台（Proton 访客在 macOS 限制） | OpenVPN/WireGuard/WARP via WG/Proton/VPN Gate/HTTP/SOCKS 配置导入、批量导入、增删改、切换/应用、退出呈现、DNS 过渡 | `chain_proxy_test.dart`（49 项）、`chain_batch_import_test.dart`、`chain_file_import_test.dart`、`chain_summary_rename_test.dart`、`chain_exit_presentation_test.dart`、`chain_dns_transition_test.dart`、`vpngate_test.dart`、`vpn_gate_*`；Rust `gate-openvpn`/`gate-platform`；`cargo test -p gate-openvpn --features interop-test --locked` | Flutter、Rust、OpenVPN/WireGuard 二进制、真实服务/账号 | NOT RUN（缺 Flutter/Rust；interop 未执行） | `README.md:197-201`。缺真实 OpenVPN/WireGuard 握手、Proton 登录/TOTP/访客验证、证书/密钥错误、链断线恢复、节点不可用/限流验证。 |
| 场景、档案与订阅 | 全平台 | Profiles 场景保存/预览/应用/失败结算/恢复；账号/链/端点/传输绑定；HTTPS 订阅导入、等级筛选、握手测速、绑定场景；自动端点选择 | `scenarios_test.dart`（46 项）、其余 `scenarios_*`、`scenario_*`、`endpoint_subscriptions_test.dart`、`endpoint_selection_test.dart`、`endpoint_presets_test.dart`、`scenario_gate_leases_test.dart`；Rust `gate-core`/`gate-transport` 端点测试 | Flutter、Rust、真实 HTTPS 订阅/端点网络 | NOT RUN（缺 Flutter/Rust） | `README.md:75-76,192-195`。缺真实订阅重定向/超时/证书错误/大列表/格式变化、真实 WARP 等级竞争与握手测速、跨版本迁移。 |
| VPN Gate 独立链路 | 全平台可用作链式出口 | 节点目录、国家/条件筛选、延迟/端口探测、列表渲染与导航、节点行操作、选中后链式连接、直连/代理底层切换 | `vpn_gate_directory_test.dart`、`vpn_gate_filters_test.dart`、`vpn_gate_live_probe_test.dart`、`vpn_gate_probe_port_test.dart`、`vpn_gate_rendering_test.dart`、`vpn_gate_server_row_test.dart`、`vpn_gate_summary_test.dart`、`vpn_gate_navigation_test.dart`、`vpngate_test.dart`；Python `test_gate_vpngate_underlay.py` | Flutter、Rust、真实 vpngate.net 网络 | NOT RUN（Flutter）；Python 守卫已通过 | 缺口：真实目录抓取、UDP OpenVPN 探测、节点失效/限流/HTML 变化、实际连通与断线。`vpn_gate_live_probe_test.dart` 存在不等于实网探测已执行。 |
| 诊断与日志 | 全平台 | 本地诊断、失败原因/结论、深度检查确认、复制诊断包路径、日志保留/脱敏、异步任务反馈 | `diagnostic_conclusion_test.dart`、`diagnostic_reasoner_test.dart`、`diagnostics_controller_test.dart`、`diagnostics_contract_test.dart`、`diagnostics_presentation_test.dart`、`diagnostics_copy_path_test.dart`、`gui_log_test.dart`、`diagnostic_run_panel_test.dart`；Python `test_diagnostic_rules.py` 等 | Flutter、平台日志/文件系统 | NOT RUN（Flutter）；Python 守卫已通过 | `README.md:74,211-213,227`。缺真实故障（DNS/代理/证书/权限）诊断结论、系统日志采集、真实脱敏内容、日志轮转实机验证。 |
| 网络质量 | 全平台 | 延迟/丢包/吞吐/可用性、队列、60 秒趋势、采样时间、深测请求的用户确认、页面离开后的资源处理 | `network_quality_controller_test.dart`、`network_quality_screen_test.dart`、`network_quality_trace_test.dart`、`quality_presentation_test.dart`、`quality_rebuild_scope_test.dart`、`sampling_timing_test.dart`、`source_sampling_test.dart`、`traffic_chart_test.dart` | Flutter、真实网络 | NOT RUN（缺 Flutter） | `README.md:213,254`。缺真实网络波动、60 秒趋势刷新、页面离开/后台资源释放、HTTP/2 丢包与 PMTU 不可用的用户呈现。 |
| 更新、安装、卸载与数据清理 | 全平台（包格式各异） | 更新检查/确认下载、断点与并发/安装器启动、安装失败保留包、退出清理竞态、退出时取消更新下载、清除数据确认、卸载残留、更新结果提示 | `update_downloader_test.dart`、`audit_cleanup_test.dart`、`clear_data_panel_test.dart`、`settings_update_result_test.dart`、`app_controller.dart:3178-3183`；Python `test_gate_update_*`、`test_gate_clear_install_feedback.py`、`test_gate_update_exit_race.py` | Flutter、Rust、平台安装器 | NOT RUN（Flutter）；Python 守卫已通过 | `README.md:164`。缺真实 MSI/DMG/AppImage/APK 升级、签名校验、磁盘满/权限不足、安装中关机/重启、重启后状态迁移。 |
| Windows 桌面集成 | Windows 10 2004+ x64-v2 / ARM64 | 托盘状态与 TUN/系统代理入口、单实例、开机启动、关闭到托盘、窗口几何、Ctrl+1–4/Ctrl+S/F5、恢复入口、安装器服务 | `windows_recovery_test.dart`、`windows_recovery_entry_test.dart`、`windows_paths_test.dart`、`desktop_shortcuts_test.dart`、`flutter_windows_backend_test.dart`、`window_frame_test.dart`、`audit_platform_feedback_test.dart`；Rust `gate-platform`/`gate-update`/`gate-uninstall`；Python 安装器守卫 | Windows 实机 + Flutter/Rust + UAC | NOT RUN（缺 Flutter/Rust；当前主机为 Windows 11 22621，但未装工具链/未启动应用） | `README.md:217`。缺实机托盘、快捷键、开机启动注册表、单实例唤起、DPI/多显示器、升级/卸载/UAC 验证。 |
| macOS 桌面集成 | macOS 13+ arm64/x86_64 | 后台服务、系统 TUN/代理、菜单栏、Keychain 单次授权、退出清理、窗口几何/布局、事件帧 | `macos_desktop_layout_test.dart`、`macos_event_frames_test.dart`、`macos_keychain_access_test.dart`、`macos_quit_test.dart`、`macos_service_test.dart`、`macos_desktop_layout_test.dart`、`macos_quit_test.dart`；Rust `gate-macos-runtime` | macOS 13+ 实机、Xcode/Flutter/Rust、签名身份 | NOT RUN / BLOCKED（非 macOS） | `README.md:270-277`。缺安装未公证 DMG、PF/DNS/路由恢复、菜单栏、Keychain、后台服务授权实机验证。 |
| Linux 桌面与后台服务 | Ubuntu 22.04+/Debian 12+/支持 Fedora；amd64/arm64 | AppImage/deb/rpm、GNOME/KDE/Cinnamon/DDE 集成、systemd 服务、Secret Service、首启/启动/窗口恢复 | `linux_desktop_test.dart`、`linux_desktop_golden_test.dart`、`linux_preferences_store_test.dart`、`linux_startup_test.dart`、`desktop_engine_client_test.dart`；`.github/workflows/linux.yml` 的 Linux runner 测试 | Linux 实机/VM、Flutter/Rust/Go | NOT RUN / BLOCKED（非 Linux） | `README.md:150,163,217,274-275`。缺 systemd 安装/启动/失败恢复、Secret Service、桌面环境差异、Wayland/X11、包升级实机验证。 |
| Android / Android TV | Android 8.0 API 26+；arm64-v8a/x86_64/armeabi-v7a | VpnService、Quick Settings tile、启动快捷方式、开机恢复、TV 遥控/焦点/文本输入、按应用代理三模式、Always-on/Block connections without VPN 限制、备份 | `android_control_operation_workflow_test.dart`、`android_passive_observation_test.dart`、`mobile_home_test.dart`、`tv_focus_restore_test.dart`、`tv_navigation_test.dart`、`tv_input_regression_test.dart`、`tv_text_input_test.dart`、`zero_trust_*`、`foreground_observation_test.dart`；Rust `gate-android` | Android SDK/设备/模拟器、Flutter/Rust | NOT RUN / BLOCKED（无 SDK/设备） | `README.md:151,218-219,253`。缺真机 VpnService 权限/断开、Quick Settings、TV 遥控、按应用代理与锁屏、备份导入、进程被杀后的 Kill Switch 失效验证。 |
| 隐私、安全与发布合约 | 全平台 | 必需服务器公钥校验、系统凭据存储、无遥测、诊断脱敏、导出/备份明文警告、发布说明/版本/签名/依赖与工作流守卫 | `tool/tests/`（47 文件 201 项，已运行通过）；`audit_cleanup_test.dart` 等 | Python（已通过）；系统凭据库与安装包（BLOCKED） | Python PASS；系统/网络级 NOT RUN/BLOCKED | `README.md:222-249`。缺真实凭据库权限、诊断包内容检查、抓包验证目的地、签名/哈希、SBOM/供应链审计。 |
| 国际化、主题与可访问性 | 全平台，21 语言 | 21 语言文案、浅/深主题、排版/字重/布局/焦点/可访问性、页面一致性、golden 视觉回归 | `localization_coverage_test.dart`、`profiles_localization_test.dart`、`traditional_chinese_locale_test.dart`、`design_system_test.dart`、`settings_accessibility_test.dart`、`page_consistency_test.dart`、`*_golden_test.dart`；Python l10n 守卫 | Flutter、金标准基线、各平台字体/屏幕阅读器 | NOT RUN（Flutter）；Python 守卫已通过 | `README.md:78,220`。缺 21 语言人工读校/截断/从右到左（ar/fa）与字体回退、真实屏幕阅读器（Narrator/VoiceOver/TalkBack）；golden 只验证快照一致，不验证审美或可用性。 |
| 构建、工具链与发布 | CI 各平台 | 固定 Flutter/Go/Rust 版本、CI 全工作流、可复现构建、安装器打包、更新分发与回滚 | `.github/workflows/ci.yml`（`rust` 在 127–152 行、Flutter 在 361/367/426 行）、`.github/workflows/linux.yml`（85/94/106 行）、`.github/workflows/gate-build.yml`（150–269 行）；Python workflow/version/release 守卫 | Flutter/Rust/Go、CI 触发权限、签名/发布凭证 | NOT RUN（无工具链/未触发 CI）；Python 合约守卫已通过 | `docs/HANDOVER.md:48-162`。缺当前脏补丁在 CI 的完整执行、各平台打包构建、签名/发布资产/CDN 更新端到端与回滚演练。 |

## 边界与风险覆盖矩阵

图例：`有` = 存在针对该类的自动化测试断言（但 Dart/Rust 部分本轮未执行）；`部分` = 有间接或只覆盖部分子场景；`无` = 未找到直接覆盖；`N/A` = 该类别不适用；`BLOCKED` = 类别相关但必须真实平台/权限/网络证据。

| 领域 | 空/畸形输入 | 重复/并发操作 | 超时/部分失败 | 重启/退出/清理 | 平台权限或系统状态 | 缺口说明 |
| --- | --- | --- | --- | --- | --- | --- |
| 首启引导 | 部分 | 部分 | 有 | 部分 | BLOCKED | `onboarding_client_test.dart` 验证初始请求超时不重放注册；缺真实首启权限失败。 |
| 账户与身份 | 有 | 部分 | 有 | 部分 | BLOCKED | 身份导入、删除/保存竞态有 Dart 测例；缺真实服务与凭据库。 |
| 连接与恢复 | 部分 | 有 | 有 | 有 | BLOCKED | 自动启动能力重试、断线恢复有测例；缺真实网络切换与 Kill Switch 泄漏。 |
| 传输与性能 | 部分 | 部分 | 部分 | 部分 | BLOCKED | 策略/拥塞/多路复用有测例；缺真实弱网、offload 与跨重启会话行为。 |
| 输出与系统代理 | 部分 | 有 | 部分 | 有 | BLOCKED | 网络保存代际/失败提示有测例；缺系统代理失败与重启恢复实机证据。 |
| 路由、广告与地区分流 | 有 | 部分 | 部分 | 部分 | BLOCKED (Android lockdown) | 规则冲突校验有测例；缺真实流量命中与 Ads 更新失败。 |
| DNS | 有 | 部分 | 部分 | 部分 | BLOCKED | DoH/DoT 编辑与过渡有测例；缺抓包确认加密与失败不回退明文。 |
| 链式代理（含 VPN Gate） | 有 | 部分 | 部分 | 部分 | BLOCKED | 配置导入/批量导入有测例；缺真实 OpenVPN/WireGuard/Proton/VPN Gate 端到端。 |
| 场景、档案与订阅 | 有 | 有 | 有 | 有 | 部分 | 场景结算/租约/恢复有测例；缺真实订阅服务与跨版本迁移。 |
| 诊断与日志 | 有 | 部分 | 部分 | 部分 | BLOCKED | 失败码/诊断规则 Python 守卫已通过；缺真实故障日志采集与脱敏。 |
| 网络质量 | 无 | 有 | 部分 | 部分 | BLOCKED | 质量控制器/采样有测例；缺畸形网络数据输入测试与真实长时趋势。 |
| 更新、安装、卸载与数据清理 | 有 | 有 | 有 | 有 | BLOCKED | 下载器大小不匹配/重定向超时、更新与清理竞态有测例；缺真实安装器/磁盘满/权限失败。 |
| Windows 桌面集成 | 有 | 部分 | 无 | 有 | BLOCKED | 路径/窗口/恢复有测例；缺单实例并发、托盘与安装器权限实机验证。 |
| macOS 桌面集成 | 部分 | 部分 | 部分 | 有 | BLOCKED | 退出/服务/Keychain 有测例；缺 macOS 实机。 |
| Linux 桌面与后台服务 | 部分 | 部分 | 部分 | 有 | BLOCKED | 偏好存储/启动有测例；缺 systemd/Secret Service/桌面环境实机。 |
| Android / Android TV | 部分 | 有 | 部分 | 有 | BLOCKED | 控制工作流/被动观察/TV 输入有测例；缺 VpnService、按应用代理与进程被杀场景。 |
| 隐私、安全与发布合约 | 有（Python） | 部分 | N/A | 有（部分） | BLOCKED | Python 合约守卫已通过；缺真实凭据库权限、签名/供应链/抓包。 |
| 国际化、主题与可访问性 | 有（部分） | N/A | N/A | 部分 | BLOCKED | Python l10n/键一致性已通过；缺人工读校、RTL/字体与真实屏幕阅读器。 |
| 构建、工具链与发布 | 有（部分） | 部分 | N/A | 部分 | BLOCKED | Python workflow/version 守卫已通过；缺实际 CI、构建、签名与发布回滚。 |

## 跨平台与原生集成覆盖

| 平台 | 支持状态（据 README） | 自动化测试存在 | 本轮本机可执行 | 真实平台验收 |
| --- | --- | --- | --- | --- |
| Windows | Windows 10 2004 / build 19041+，x64-v2 / ARM64 安装 EXE、MSI 更新 | Dart Windows 组、Rust platform/update/uninstall、Python 安装器守卫 | 仅 Python 合约测试；无 Flutter/Rust | **BLOCKED**（待另行确认实机/VM 与系统级动作） |
| macOS | macOS 13+，Apple Silicon / Intel DMG，后台服务、Keychain | Dart macOS 组、Rust macos-runtime、CI macOS job | 无（非 macOS） | **BLOCKED** |
| Linux | Ubuntu 22.04+、Debian 12+、支持 Fedora；AppImage/deb/rpm，systemd | Dart Linux 组、CI Linux runner | 无（非 Linux） | **BLOCKED** |
| Android / Android TV | Android 8.0 API 26+，arm64-v8a/x86_64/armeabi-v7a/universal APK | Dart Android/TV 组、Rust gate-android、CI Android host | 无（无 SDK/设备） | **BLOCKED** |
| iOS / 商店 / 公共 CLI | 明确不在当前发布范围（`README.md:265-268`） | 不适用 | 不适用 | 不纳入本轮验收 |

## 证据索引

- 功能范围：`README.md:67-308`。
- Dart 测试入口：`apps/gate_gui/test/`（162 文件）；CI 非 golden 入口：`.github/workflows/ci.yml:361`；Linux 入口：`.github/workflows/linux.yml:93-94`；本分支 CI：`.github/workflows/gate-build.yml:150-269`。
- Rust 测试入口：`.github/workflows/ci.yml:127-152`（fmt、clippy、workspace test、openvpn interop、quiche/smoltcp）。
- Python 合约/工具守卫：`tool/tests/`（47 文件、201 项，本机实际通过）；命令与输出见 `gate-test-results.md`。
- 交付与发布规则：`docs/HANDOVER.md:17-162`、`docs/HANDOVER.md:163+` 发布记录。
