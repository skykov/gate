# 池与探针的运行手册

这份文档只写「现在线上跑的是什么、坏了看哪里、怎么手动跑一次」。命令都在源站
`ubuntu@168.107.49.56` 上执行，全部带 `sudo -n`。

## 三个定时器

| 单元 | 节奏 | 做什么 |
| --- | --- | --- |
| `gate-pool.timer` → `gate-pool.service` | 每 10 分钟（整 0 分） | 抓 `https://www.vpngate.net/api/iphone/`，更新状态、写快照，`ExecStartPost` 跑一次校验 |
| `gate-pool-probe.timer` → `gate-pool-probe.service` | 每 10 分钟（5 分起） | 在独立网络命名空间里对节点真开 OpenVPN 隧道 + 证书校验 HTTPS，把结果写回 `vpn_probe` |
| `gate-geo-refresh.timer` → `gate-geo-refresh.service` | 每 6 小时（17 分） | 从规则数据源获取 `cn.dat`/`geoip.dat`/`dlc.dat`，校验 sha256 后原子换入 |

静态分发由 `gate-dist.service`（`/opt/gate-dist/serve.py`，监听 8766）负责，前面是
`cloudflared`。`/files/*` 与任何 `/vpngate/<commit>/pool/configs/*` 都是
`public, max-age=31536000, immutable`；其余文档一律 `no-store`。

## 手动跑一次

```bash
sudo -n systemctl start gate-pool.service          # 抓取 + 快照 + 校验
sudo -n systemctl start gate-pool-probe.service    # 只探一轮
sudo -n python3 /opt/gate-pool/validate_pool.py /srv/gate-dist/vpngate
sudo -n python3 /opt/gate-pool/check_probes.py     # 覆盖数与最近样本
sudo -n journalctl -u gate-pool-probe.service -n 20 --no-pager
```

## 探针怎么工作

每轮把**当前清单里的全部节点**都测一遍（`MAX_SWEEP=200` 封顶，最久没测的排在前面）。
每个 worker 是一个独立命名空间（`gateprobe`、`gateprobe1`…`gateprobe3`，`setup_probe_ns.sh <ns>`
各自建一条 veth + 子网 + MASQUERADE 规则），`vpn_probe.py` 用线程池把候选按轮转切片并行探测。
客户端把超过 15 分钟的远测结果当过期，所以一轮应在一个 10 分钟定时槽内跑完：4 个命名空间下
99 个节点近期实测约 6–7 分钟（2026-12-23 日志）。每测完一个节点就原子写一次 `vpn-probes.json`，被 `TimeoutStartSec=1800`
杀掉也只会丢在测的那一个。

`vpn_probe.py` 会 `ip netns exec <ns>` 起一个短命的 `openvpn --config`，隧道起来后
在同一个命名空间里发一次 `https://1.1.1.1/` 验证出口，成功即 `verified/connected`
（附 `https_ms`），失败按阶段记 `failed/openvpn` 等。**不要给探针加
`--auth-user-pass`**：实测加了之后原本能连的节点会被判 `AUTH_FAILED`。

命名空间由 `setup_probe_ns.sh <ns>` 建：`gateprobe` 是 `10.200.0.2/24` 走 `veth-p/veth-g`，
`gateprobeN` 是 `10.(200+N).0.2/24` 走 `vpN/vgN`；转发在 `FORWARD` 链第 1、2 条放行双向，
第 3 条 REJECT 兜底。`gate-pool-probe.service` 的四个 `ExecStartPre` 每次启动前自动检查并重建
`gateprobe`、`gateprobe1`、`gateprobe2`、`gateprobe3`（命名空间不会跨重启保留，脚本也能修复
半创建的 veth 对）；手动执行 `sudo -n bash tool/gate_pool/setup_probe_ns.sh <ns>` 仅用于一次性修复。
`vpn_probe.py` 启动时按实际存在的命名空间数分配 worker（只剩 1 个也能跑，只是慢）。

**不要用 `pkill -x openvpn` 做清理**：四个网络命名空间共用同一个 PID 命名空间，一杀就是全部 worker
正在握手的 openvpn。只结束自己 Popen 出来的那个进程（terminate → kill）。2026-12-16 第一次并行扫
就因为 finally 里的 pkill，99 个节点里 52 个原本 verified 的被误杀成 failed。

## 池子的取舍

- 线上在用的节点优先，`score` 降序，最多 5000 条（客户端上限）。
- 下线节点保留 2 天（收藏夹还能连），但**从没通过隧道测试**的下线节点 6 小时即删——
  它们在客户端只会显示成「未知」。
- 每份状态按 `data_commit` 生成快照，只留最新 6 个；客户端按
  `https://<origin>/vpngate/<commit>/pool/servers.json` 取固定字节。
- 清单里的 `files` 只列 `pool/servers.json` 与 `pool/countries.json`。把每个配置也列进去
  会把索引撑破客户端的 64 KiB 上限。

## 镜像同步（jsDelivr 回退链）

- 镜像 `skykov/gate-pool` 的 GitHub schedule 不触发（实测该仓库 schedule 从不跑），
  所以源站 VPS 自己按需派发：`gate-pool-mirror.timer` 在每 10 分钟的 `*:2/10` 跑
  `tool/gate_pool/mirror_dispatch.py`，读 `/srv/gate-dist/vpngate/pool/latest.json` 的
  `data_commit`，查镜像 tag `pool-<commit>`；404 就
  `POST /repos/skykov/gate-pool/actions/workflows/sync.yml/dispatches`（ref `main`）。
  tag 已存在则什么都不做。口令放 `/etc/gate-pool-mirror.token`（root 0600）。
- 镜像落后时的客户端回退链：raw origin 固定提交地址 → 5 个 jsDelivr host 的
  `@pool-<commit>` tag → 都失败才请求无版本 branch（内容仍须匹配 manifest 摘要）。
  2026-12-16 16:25Z 复现：branch 的 `countries.json` 是前一天缓存的 1134 B（sha
  `559ea0b6…`），而 manifest 要 1189 B（sha `f1e52fea…`），于是客户端记
  `VPN Gate directory has an invalid schema or checksum`。派发修复后同 commit
  的 tag 路径 5 host 全 200 且 sha 匹配；引擎管道探针 `.tmp\pipeprobe_gate2.py`
  从本机（raw 超时）走 CDN tag 成功 `stage=complete`，264 条节点 verified 158 /
  unknown 5 / failed 101，15 分钟内新鲜 verified 68。
- 自动验证（2026-12-16 08:40–08:43Z）：`gate-pool.service` 发布 `d55b6bdc48d9bed6d076f51471f4e8b382d538cf`（244 节点）后，`gate-pool-mirror.timer` 于 08:42:15Z 触发，`mirror_dispatch.py` 输出 `dispatched sync.yml for pool-d55b6bdc…`，workflow run `49755955851` success，tag `pool-d55b6bdc48d9bed6d076f51471f4e8b382d538cf` 已出现在 `skykov/gate-pool`。

## 已知边界

- 若 GitHub Actions 派发后在 origin 下一次发布前还没跑完，新 commit 的 tag 会缺失，
  此时客户端只有 raw origin 可用；镜像 tag 是在 workflow 成功结束后才出现。
- 探针只验证「能开隧道 + 能发一次 HTTPS」，不代表带宽与稳定性。
