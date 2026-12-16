# 池与探针的运行手册

这份文档只写「现在线上跑的是什么、坏了看哪里、怎么手动跑一次」。命令都在源站
`ubuntu@168.107.49.56` 上执行，全部带 `sudo -n`。

## 三个定时器

| 单元 | 节奏 | 做什么 |
| --- | --- | --- |
| `gate-pool.timer` → `gate-pool.service` | 每 10 分钟（整 0 分） | 抓 `https://www.vpngate.net/api/iphone/`，更新状态、写快照，`ExecStartPost` 跑一次校验 |
| `gate-pool-probe.timer` → `gate-pool-probe.service` | 每 10 分钟（5 分起） | 在独立网络命名空间里对节点真开 OpenVPN 隧道 + 证书校验 HTTPS，把结果写回 `vpn_probe` |
| `gate-geo-refresh.timer` → `gate-geo-refresh.service` | 每 6 小时（17 分） | 从上游取 `cn.dat`/`geoip.dat`/`dlc.dat`，校验 sha256 后原子换入 |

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

`vpn_probe.py` 会 `ip netns exec gateprobe` 起一个短命的 `openvpn --config`，隧道起来后
在同一个命名空间里发一次 `https://api.ipify.org` 验证出口，成功即 `verified/connected`
（附 `https_ms`），失败按阶段记 `failed/openvpn` 等。**不要给探针加
`--auth-user-pass`**：实测加了之后原本能连的节点会被判 `AUTH_FAILED`。

批量是自适应的：剩余未测多于 200 时一轮 24 个，多于 40 时 16 个，接近铺满时 8 个。
一轮的耗时被 `TimeoutStartSec=1200` 兜住。

命名空间由 `setup_probe_ns.sh` 建：`gateprobe` 里 `10.200.0.2/24` 走 `veth-p`，转发在
`FORWARD` 链第 1、2 条放行双向，第 3 条 REJECT 兜底。

## 池子的取舍

- 线上在用的节点优先，`score` 降序，最多 5000 条（客户端上限）。
- 下线节点保留 2 天（收藏夹还能连），但**从没通过隧道测试**的下线节点 6 小时即删——
  它们在客户端只会显示成「未知」。
- 每份状态按 `data_commit` 生成快照，只留最新 6 个；客户端按
  `https://<origin>/vpngate/<commit>/pool/servers.json` 取固定字节。
- 清单里的 `files` 只列 `pool/servers.json` 与 `pool/countries.json`。把每个配置也列进去
  会把索引撑破客户端的 64 KiB 上限。

## 已知边界

- 镜像 `skykov/gate-pool` 的定时器在 GitHub 上不触发（那个仓库的 schedule 从不跑），
  所以镜像只在我们手动 `workflow_dispatch` 时同步；客户端拿不到 tag 时会退回 origin。
- 探针只验证「能开隧道 + 能发一次 HTTPS」，不代表带宽与稳定性。
