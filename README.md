# orca-local-patches

Local patches we apply on top of upstream [Orca](https://github.com/stablyai/orca) releases.

**Base**: upstream tag **v1.4.280** (commit `16dc39cfb7b`).
Applied to a pristine checkout of that tag, in order:

```bash
git clone --depth 1 --branch v1.4.280 https://github.com/stablyai/orca.git orca
cd orca
git am /path/to/patches/*.patch
```

## Patches

| # | 内容 | 上游情况 |
|---|---|---|
| 0001 | 主机去重改为**端点三元组**(host+port+username) | 上游按 alias 判重;这是我们唯一"改上游语义"的分叉 |
| 0002 | `orca host add` CLI 命令 | 上游只有 UI,无此命令 |
| 0003 | `host list` 增加 endpoint/source 列 | 上游无这两列 |
| 0004 | web 端 robots.txt + sitemap.xml | 部署定制 |
| 0005 | `host add` 帮助文本 | 配套 0002 |
| 0006 | 恢复 `host test`(连接宿主/触发 orcad 部署) | 上游删除了该命令 |
| 0007 | `host stop` / `host forget` CLI（含 headless 可用的 `managedServer.forgetLocal`） | Stop…/Forget… 只有 UI；`managedServer.*` 在 headless serve 不发布 actions |
| 0008 | forget 只删 runtime-owned 宿主；用户自建（仅 fenced）只释放 claim | 与桌面 forget 语义对齐（CodeRabbit 复审发现） |

## Why

我们用 orca 管理一批隔离的远程执行机(railans 箱/云主机)。
`host add` 让我们能用 CLI 自动登记宿主;`host test` 是触发 orcad 部署的唯一 CLI 入口;
三元组去重是为了支持"同一网关、不同端口"的多台机器(上游按 alias 判会误拒)。

Orca is MIT licensed, Copyright (c) 2026 Lovecast Inc. See [LICENSE](LICENSE).
