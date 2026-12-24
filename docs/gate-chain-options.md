# 链式出口可选来源

本文回答一个问题：除了已经内置的几种出口，还有哪些「可以串在 GateRoute 后面」的代理/隧道能选，各自要什么条件。

结论先说：**能用的不少，但真正零门槛且值得放进选择列表的只有四个**（VPN Gate、Cloudflare WARP、Tor SOCKS5、VPNBook WireGuard/OpenVPN）。其余要么需要账号，要么稳定性不足以做成产品选项。

## 现有支持面

`ChainSource`（`apps/gate_gui/lib/models/chain_exit_models.dart:3-19`）已经能跑这些出口：

| 出口 | 凭据 | 需要什么 |
| --- | --- | --- |
| OpenVPN 自定义 | 用户提供 .ovpn + 账号 | 无（文件导入即可） |
| WireGuard 自定义 | 用户提供配置 | 无 |
| WARP via WireGuard | 无 | 自动注册设备，已有实现 |
| VPN Gate | 无 | 内置，社区公共中继 |
| HTTP 代理 | 无 | 填 host:port |
| SOCKS5 代理 | 无 | 填 host:port |
| Proton VPN | Proton 账号 | 登录 + 免费档位限速 |

也就是说：**只要某个来源最终能表现为上面七种之一，就不用改代码**，用户在界面上填/导入即可。真正需要开发的是「一键拉取列表并挑选」，那是数据源适配，不是协议适配。

## 候选清单

### 1. VPN Gate（已内置，最该做成默认）

- 协议：OpenVPN over TCP/UDP，公共中继，无需账号。
- 现状：`crates/gate-core/src/vpngate/` 已有镜像拉取、延迟探测与 `probe_port` 贯通。
- 值得做的：中继质量波动大，选路策略比来源更重要。已在 1.0.3 里做了 15 分钟过期 + 本机 TCP 实测，继续按这个方向走。

### 2. Cloudflare WARP（已内置 WireGuard 变体）

- 协议：WireGuard，出口 IP 属于 Cloudflare。
- 价值：延迟低、几乎不掉线，适合当「固定底座」再串 VPN Gate。
- 注意：WARP 出口被部分流媒体/CDN 识别为机房 IP，不等于匿名。

### 3. Tor SOCKS5（零协议工作量）

- 协议：SOCKS5，本地 `127.0.0.1:9050`。
- 接法：用户装 Tor Browser 或 `tor` 服务，GateRoute 的链式出口选 SOCKS5 填 `127.0.0.1:9050`。
- 优点：不需要任何新代码，纯粹是文档 + 一条预置项。
- 缺点：Tor 出口普遍被目标站点拦截，速度慢；作为「最后一跳」体验差，作为「审计/研究」用途尚可。

### 4. VPNBook（OpenVPN + WireGuard，免注册）

- 协议：OpenVPN（TCP 443/80、UDP 53/25000）、WireGuard（UDP 443/80/123/25018）。
- 凭据：站点公开的共享用户名/密码，每天更换。
- 接法：用户下载 .ovpn / WireGuard 配置，走「自定义」入口导入，**无需改代码**。
- 风险：共享凭据意味着同出口有大量陌生人；官方明确不承诺带宽与隐私。做「预置但默认关闭」比较合适。

### 5. Psiphon（本地 HTTP 代理）

- 协议：客户端在本机开 HTTP 代理（常见 8080/8081），GateRoute 填 HTTP 代理即可。
- 优点：抗封锁能力强，可作为「前置跳板」。
- 缺点：需要用户先跑 Psiphon 客户端，链路是 应用 → Psiphon → 目标，GateRoute 只做串联。

### 6. Proton VPN 免费档（已内置后端）

- 协议：WireGuard。
- 需要账号；免费档限速、限国家。已有 `protonServerId` 与自动选服，属于「已支持但需要登录」。

### 7. 商业机场 / Shadowsocks 订阅

- 协议：Shadowsocks / VMess / Trojan，**当前不支持**。
- 要不要做：这类订阅是中文用户最熟悉的一类资源，但引入意味着新的协议栈（SS/Trojan 需要额外 crate 与混淆参数），且订阅链接天然含凭据，属于产品决策而不是工程细节。
- 建议：先不做协议；如果要做，优先做「HTTP/SOCKS5 前置 + 现有隧道」的组合，成本最低。

### 8. 公共代理列表（free-proxy-list / ProxyScrape 之类）

- 协议：HTTP/SOCKS5，匿名公开。
- 现实：存活期以小时计，误报率高，几乎全部被 Cloudflare 标记。
- 建议：不做成产品功能；只作为调试素材。

## 可执行的验证工具

`tool/check_chain_endpoints.py` 读一个候选清单（host/port/协议），做两件事：

1. TCP 握手计时（判断端点是否活着）；
2. 如果给了 `--proxy`，通过 GateRoute 本地代理发一次 HTTP `CONNECT`（或 SOCKS5 握手），确认链路真的能出网。

用法：

```bash
python tool/check_chain_endpoints.py packaging/chain-candidates.json
python tool/check_chain_endpoints.py packaging/chain-candidates.json --proxy 127.0.0.1:1080
```

候选清单见 `packaging/chain-candidates.json`，字段：

```json
{ "name": "vpnbook-us1", "protocol": "openvpn", "host": "us1.vpnbook.com", "port": 443, "note": "共享凭据，每日更换" }
```

## 本机实测（2026-12-13，非结论性）

在这台机器上：

- `api.protonvpn.ch:443` 可连接（780ms）。
- `vpnbook.com` / `us16.vpnbook.com` / `www.vpngate.net` 的 DNS 返回了 Facebook 段地址（`199.59.149.235`、`45.114.11.238`、`157.240.1.9`），是本机 DNS 被污染的表现，不能据此判断这些服务不可用。
- `127.0.0.1:9050`、`127.0.0.1:40000` 未监听（本机没跑 Tor / warp-plus）。

所以：**可达性必须由用户所在网络实测**，这也是上面那个检查脚本存在的理由。

## 推荐顺序

1. VPN Gate（已内置，继续优化选路）；
2. Cloudflare WARP（已内置，做稳定底座）；
3. VPNBook（预置配置 + 默认关闭，零代码接入）；
4. Tor SOCKS5（文档 + 预置项，零代码）；
5. Psiphon（文档，前置跳板）；
6. Proton 免费档（已有后端，补登录引导）；
7. Shadowsocks / Trojan 订阅（需要协议栈，单独立项再评估）。
