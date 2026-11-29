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
| 0001 | 主机去重改为**端点三元组**(host+port+username) | 上游 #51067(已合并,源自我们的 issue #51036)把添加对话框也改成了按端点判重,但 RPC 层仍无查重。下次对齐必然冲突,需重估去留 |
| 0002 | `orca host add` CLI 命令 | 上游无此命令。我们的 PR #51033 已关(与 #42898 重复);#42898 合并后本条可删 |
| 0003 | `host list` 增加 endpoint/source 列 | 上游无这两列 |
| 0004 | web 端 robots.txt + sitemap.xml | 部署定制 |
| 0005 | `host add` 帮助文本 | 配套 0002 |
| 0006 | 恢复 `host test`(连接宿主/触发 orcad 部署) | 上游删除了该命令 |
| 0007 | `host stop` / `host forget` CLI(含 headless 可用的 `managedServer.forgetLocal`) | 与上游 PR #51081 是同一改动。Stop…/Forget… 只有 UI;`managedServer.*` 在 headless serve 不发布 actions |
| 0009 | `orca bot create --confirm`:新增 owner-CLI RPC `bots.createOwner`(host-admin,默认拒绝时 CLI 也能直建) | 本地定制;上游 issue #51556 / PR #50058 / Draft #51558 用“默认拒绝 + 显式 opt-in”方案,合并后本条可删 |

## 0007 的来历

2026-11-28 与 PR #51081 对齐后重做为一条(原 0007 + 0008 合并):`forgetLocal` 在 serve 启动、RPC 绑定之前接线;委托桌面 Forget 的同一段本地清理序列;只删本运行时创建的 SSH 宿主;两条命令都要 `--yes`;拒绝一律报错而不是打印成功。在这条基线上的适配:方法经 `ALL_RPC_METHODS` 注册(v1.4.280 还没有惰性分组),接线点在 `registerHeadlessServeSshHandlers`,处理器独立成文件以守住行数上限。

## Why

我们用 orca 管理一批隔离的远程执行机(railans 箱/云主机)。
`host add` 让我们能用 CLI 自动登记宿主;`host test` 是触发 orcad 部署的唯一 CLI 入口;
三元组去重是为了支持"同一网关、不同端口"的多台机器(上游按 alias 判会误拒)。

Orca is MIT licensed, Copyright (c) 2026 Lovecast Inc. See [LICENSE](LICENSE).
