# Where chain exits come from / 链式代理的出口来源

GateRoute 的链式代理有七种来源，但「来源」只是协议，不是供应商：真正决定能不能用的
是可获得的出口。本文记录 2026-12-12 实测过的一批出口供给，包含取样方式、可用
率和已知限制。所有数字都可以用 `tool/chain_source_survey.py`、`tool/gate_probe.py`
与 `tool/openvpn_source_check.py` 重跑，脚本只做握手与一次极小请求，不写任何远端。

Chain proxy has seven sources, but a source is a protocol, not a supplier. What
decides whether an exit works is supply. This note records the supplies measured
on 2026-12-12, how each was sampled, its hit rate and its limits. Reproduce with
`tool/chain_source_survey.py`, `tool/gate_probe.py` and
`tool/openvpn_source_check.py`; each script performs a handshake and one tiny
request, and writes nothing to any remote.

## Summary / 结论

| Supply | Source it feeds | Sampled | Working | Median | Verdict |
| --- | --- | --- | --- | --- | --- |
| VPN Gate CSV feed | **VPN Gate** (OpenVPN) | 40 entry points | 39 | 41 ms | Primary supply; already integrated |
| VPN Gate CSV feed (2026-12-13 re-run) | **VPN Gate** (OpenVPN) | 60 entry points | 56 | 38 ms | Still the primary supply after a week |
| ProxyScrape free lists | **SOCKS5**, **HTTP** | 20 + 20 entries | 12 + 12 | — | Usable spare capacity, short-lived |
| ProxyScrape free lists (2026-12-13 re-run) | **SOCKS5**, **HTTP** | 25 + 25 entries | 6 + 15 | 1438 / 1015 ms | Half the HTTP entries still forward; SOCKS5 is the weaker half |
| TheSpeedX `PROXY-List` | **SOCKS5**, **HTTP** | 20 + 20 entries | 4 + 2 | — | Mostly dead; not worth wiring |
| Own host via SSH `-D` | **SOCKS5** | 1 (verified twice) | 1 | — | Best private exit; nothing to guess |
| WARP via WireGuard | **WARP via WireGuard** | — | — | — | Built in; free tier, own key |
| Proton VPN free | **Proton VPN** | — | — | — | Needs a manual account, then works |
| VPNBook bundles | **OpenVPN** | 0 config links | 0 | — | No longer machine-readable |

## VPN Gate / VPN Gate 列表

`https://www.vpngate.net/api/iphone/` 是一份 CSV，第 15 列是 base64 的 OpenVPN
配置，监听端口只在配置里的 `remote` 行出现——列表本身没有端口列，所以「能看到
的国家」和「能连的端口」必须分别解析。2026-12-12 从一台欧洲 VPS 取前 40 个 TCP
入口点握手：39 个可达，中位 41 ms；2026-12-13 在同一台 VPS 上重跑 60 个入口点：
56 个可达，中位 38 ms（证据 `_release/gate-1.0.8/probe-from-vps.json`）。UDP
入口点不参与 TCP 握手，脚本会跳过而不是记为失败。

The CSV's fifteenth column is a base64 OpenVPN profile; the listening port only
exists inside its `remote` line, so country and port have to be parsed
separately. Probing the first 40 TCP entry points from a European VPS on
2026-12-12 reached 39, median 41 ms; re-running 60 entry points from the same
VPS on 2026-12-13 reached 56, median 38 ms (`_release/gate-1.0.8/probe-from-vps.json`).
UDP entry points are skipped rather than counted as down.

镜像发布的 `vpn_probe` 结果由第三方定时任务产生，可能是几十分钟前的观测；应用
因此把超过 15 分钟的远端结果显示为「待复测」，并在页面上做本设备的 TCP 检测。
要自己的观测，用 `tool/gate_probe.py`：它把同样的一次握手跑在你控制的机器上，
输出带时间戳与出口地址的 JSON。

The mirror's `vpn_probe` result comes from a third-party scheduled job and may be
tens of minutes old, which is why results older than 15 minutes read as awaiting
re-check and the page measures TCP from the device itself. For an observation of
your own, run `tool/gate_probe.py`: the same handshake, on a host you control,
as JSON with a timestamp and the egress address.

## Public proxy lists / 公共代理列表

`api.proxyscrape.com` 的 v4 接口按协议返回 `ip:port` 纯文本；`TheSpeedX/PROXY-List`
是仓库里的两个文本文件。同一次取样（每源 20 条，12 线程，单次 8 s）：

ProxyScrape's v4 endpoint returns `ip:port` text per protocol; `TheSpeedX/PROXY-List`
is two text files in a repository. Same sample, 20 entries per source, 12 threads,
8 s each:

```
proxyscrape-socks5: 12/20 working
proxyscrape-http:   12/20 working
speedx-socks5:       4/20 working
speedx-http:         2/20 working
```

「可用」的定义是：通过该代理取回 `http://api.ipify.org`，返回一个 IPv4 地址。
回来的地址就是它的出口，可以直接核对是不是你以为的那台机器。这类代理寿命以
小时计，来源匿名且会看到明文流量；只适合当作最外层的一跳，任何凭据都应当走
TLS 并且在代理之外校验。

"Working" means fetching `http://api.ipify.org` through it and getting an IPv4
address back; that address is its egress and can be checked against what you
expected. These proxies live for hours, are anonymous, and see cleartext. Use
them only as the outermost hop, keep credentials inside TLS, and verify hosts
outside the proxy.

## Your own host / 自有主机

一台能 SSH 的机器就是一个稳定出口，不需要在它上面装任何东西：

```
ssh -N -D 127.0.0.1:11080 user@host
```

然后在 GateRoute 里选 **SOCKS5**，主机 `127.0.0.1`、端口 `11080`。2026-12-12 用这种方式
两次核对出口地址，结果都是被连主机自己的公网地址，说明流量确实从那里出去。它
比公共代理可靠得多，也不引人注意：隧道是 SSH，出口是你认识的机器。

A host you can SSH into is a stable exit with nothing installed on it. Open the
tunnel as above, then choose **SOCKS5** with host `127.0.0.1` and that port. On
2026-12-12 two checks returned the connected host's own public address, proving
the traffic left from there. It is far more reliable than a public proxy and
draws no attention: the tunnel is SSH and the exit is a machine you know.

## WARP and Proton / WARP 与 Proton

**WARP via WireGuard** 不需要供应商：GateRoute 自己用一份免费 WARP 密钥注册，出口是
Cloudflare 的边缘。**Proton VPN** 的免费层可用，但注册要过网页验证码，只能在
浏览器里完成一次，之后的凭据由 GateRoute 保存。两者都在应用内完成，不需要外部列表。

**WARP via WireGuard** needs no supplier: GateRoute registers a free WARP key itself and
exits at Cloudflare's edge. Proton VPN's free tier works, but sign-up passes a web
captcha once in a browser; GateRoute stores the credentials afterwards. Both are
configured inside the app and need no external list.

## VPNBook / VPNBook

`vpnbook.com/freevpn` 曾经直接给出每周更新的 `.ovpn` 压缩包。2026-12-12 抓取该页
244 KB，只有一处 `ovpn` 字样、没有任何 `download*.zip` 链接，配置改由页面交互
发放，脚本拿不到。它仍然可以手动下载后作为 **OpenVPN** 配置导入，但不适合作为
自动供给。

`vpnbook.com/freevpn` used to publish a weekly `.ovpn` archive. Fetching the page
on 2026-12-12 returned 244 KB with a single mention of `ovpn` and no
`download*.zip` link: configs are handed out through the page itself now, which a
script cannot use. Downloading by hand and importing as an **OpenVPN** profile
still works; it is not a supply that can be automated.

## What to prefer / 取舍

自有主机 > WARP > VPN Gate > 公共代理。前两者可长期使用且出口可知，VPN Gate 数量
多但延迟与可用性波动，公共代理只适合临时换一次出口。任何一跳都不改变一条事实：
代理看到你交给它的明文，只有 TLS 保护应用层。

Own host > WARP > VPN Gate > public proxies. The first two are durable and have a
known egress; VPN Gate is plentiful but fluctuates; public proxies are for a
temporary change of exit only. No hop changes one fact: the proxy sees whatever
cleartext you hand it, and only TLS protects the application layer.
