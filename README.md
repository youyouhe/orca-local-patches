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
| 0001 | `ssh.addTarget` RPC 层最小去重 guard:按 **host+port+username** 三元组拒绝重复端点,报错文案与添加对话框一致 | 上游 #51067(已合并,源自我们的 issue #51036)只在渲染器侧判重,CLI 直连 RPC 仍可绕过。本补丁只留 RPC guard(渲染器改动已删),上游 #42898 合并后可删 |
| 0002 | `orca host add` CLI 命令 | 上游无此命令。我们的 PR #51033 已关(与 #42898 重复);#42898 合并后本条可删 |
| 0003 | `host list` 增加 endpoint/source 列 | 上游无这两列 |
| 0004 | web 端 robots.txt + sitemap.xml | 部署定制 |
| 0005 | `host add` 帮助文本 | 配套 0002 |
| 0006 | 恢复 `host test`(连接宿主/触发 orcad 部署) | 上游删除了该命令 |
| 0007 | `host stop` / `host forget` CLI(含 headless 可用的 `managedServer.forgetLocal`) | 与上游 PR #51081 是同一改动。Stop…/Forget… 只有 UI;`managedServer.*` 在 headless serve 不发布 actions |
| 0009 | `orca bot create --confirm`:新增 owner-CLI RPC `bots.createOwner`(host-admin,默认拒绝时 CLI 也能直建) | 本地定制;上游 issue #51556 / PR #50058 / Draft #51558 用“默认拒绝 + 显式 opt-in”方案,合并后本条可删 |

## 0007 的来历

2026-11-28 与 PR #51081 对齐后重做为一条(原 0007 + 0008 合并):`forgetLocal` 在 serve 启动、RPC 绑定之前接线;委托桌面 Forget 的同一段本地清理序列;只删本运行时创建的 SSH 宿主;两条命令都要 `--yes`;拒绝一律报错而不是打印成功。在这条基线上的适配:方法经 `ALL_RPC_METHODS` 注册(v1.4.280 还没有惰性分组),接线点在 `registerHeadlessServeSshHandlers`,处理器独立成文件以守住行数上限。

## 补丁健康

`scripts/patch-health.sh` 把每条补丁重放到上游最新代码上，回答两个问题：哪条已经打不上，哪条已经被上游吸收。CI 每周跑同一脚本并自动开 issue。

### 本地运行

```bash
scripts/patch-health.sh                                  # 默认对上游 main
scripts/patch-health.sh --upstream-ref v1.4.298          # 对指定 tag
scripts/patch-health.sh --workdir /mnt/data/git-work/orca-ph --out patch-health.md
```

脚本首次会浅克隆 `https://github.com/stablyai/orca.git`（之后只 fetch），checkout 指定 ref 并记录 `git rev-parse --short HEAD`，再按文件名顺序对每条补丁执行 `git am --3way`。补丁基于 v1.4.280，脚本会额外 fetch 该 tag 供 3-way 使用。

### 报告字段

| 字段 | 说明 |
|---|---|
| patch | 补丁文件名 |
| 结论 | `clean` = 3-way 应用成功；`conflict` = 应用失败；`obsolete` = 上游已有同名命令/文件 |
| 冲突文件 | `git am` 留下的未合并文件；3-way 在合并前失败时给出报错涉及的文件 |
| 上游证据 | 判定 `obsolete` 的依据，`路径:行`（命令定义、`managedServer.forgetLocal`、`robots.txt`/`sitemap.xml` 文件） |

报告同时写到 stdout 和 `--out`，并附每条补丁的原始 `git am` 输出尾部。退出码：全部 `clean`/`obsolete` 为 0，存在 `conflict` 为 2。

`obsolete` 的关键词表：`host add`、`host test`、`host stop`、`host forget`、`managedServer.forgetLocal`、`robots.txt`、`sitemap.xml`；命令名只在 `src/cli` 的命令定义中匹配，避免把普通文案误判为上游已实现。

### CI

`.github/workflows/patch-health.yml`：

- 触发：手动 `workflow_dispatch` + 每周一 03:00 UTC（`0 3 * * 1`）
- 权限：`contents: read`、`issues: write`
- 步骤：checkout 本仓 → `scripts/patch-health.sh --upstream-ref main` → 上传 `patch-health-report` artifact
- 有冲突时用 `gh issue create` 开标题为 `patch health: N conflicts` 的 issue；同名 open issue 已存在则追加评论，不重复开单
- 不改补丁、不提 PR、不在上游仓库发评论

### 冲突处置

- **谁修**：补丁维护人 `@youyouhe`；CI 开的 issue 是唯一账本，其他人不要另开单。
- **多久内修**：3 个工作日内 triage 并给出结论；若下一个上游 tag 发布前仍未修复，该补丁视为阻塞项，在发布对齐前必须解决或删除。
- **怎么修**：在上游新基线上重做补丁（`git am --3way` 冲突处按上游新结构适配），本地跑脚本确认变回 `clean`；若报告为 `obsolete`，确认上游证据后删除补丁并更新上面的 Patches 表，不向上游重复提交。
- **关闭条件**：脚本对 `main` 全部 `clean`/`obsolete`，冲突 issue 由维护人关闭。

## Why

我们用 orca 管理一批隔离的远程执行机(railans 箱/云主机)。
`host add` 让我们能用 CLI 自动登记宿主;`host test` 是触发 orcad 部署的唯一 CLI 入口;
三元组去重是为了支持"同一网关、不同端口"的多台机器(上游按 alias 判会误拒)。

Orca is MIT licensed, Copyright (c) 2026 Lovecast Inc. See [LICENSE](LICENSE).
