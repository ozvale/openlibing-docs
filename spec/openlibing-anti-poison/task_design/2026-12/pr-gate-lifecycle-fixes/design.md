# 技术方案

## 1. is_scan 一致生命周期（PR #167 核心）

**问题**：PR 门禁扫描任务（`poison_pr_task`）的 `is_scan` 字段区分主任务与规则触发子任务，但两条写入路径对 is_scan 的赋值/更新时机不一致，导致结果分组查询按 is_scan 过滤时表现不稳定。12 月上旬曾在查询侧尝试修复并两次回摆：

```
cae434f 排除规则任务记录 → 1174426 revert → 2bd3d04 再排除 → faa2f73 停止过滤 → 0bc6536 恢复未过滤查询
```

**最终方案（c1cc241）**：放弃查询侧 is_scan 过滤（0bc6536 恢复未过滤查询），改为在**写入侧**统一 is_scan 生命周期——任务创建、规则触发、状态更新全链路按同一规则维护 is_scan，分组正确性由数据一致性保证而非查询过滤。测试对齐业务过滤语义（df1eac1）。

## 2. 任务去重（复用初始记录）

**问题**：PR 触发重扫时 `e9e5f89` 之前会新插入一条任务记录，结果分组出现同 PR 双行。

**方案**：`fix(shield): reuse initial task instead of inserting a second record`——重扫复用初始任务记录（更新状态/时间），不插新行；source_branch / executor 回填至主记录（0c4f830）。

## 3. 凭证优先级链路

统一为「项目级优先，平台级兜底；token 优先，password 兜底」：

1. PR 扫描拉取凭证：项目级 gitcode token（a6bdc3c）→ 平台配置兜底；
2. `pullPr` / `pullGiteeVersion`（jgit）：access token 优先于 password（c4461df / 420c9ab），配套单元测试（e3ff390）；
3. git 凭证统一取自项目公共账号表（1bdf02d），避免散落配置。

## 4. 任务记录字段回填

初始 PR 任务记录创建时补齐上下文字段，明细鉴权与平台重扫路径不再取空：

| 字段                       | 提交                        |
| -------------------------- | --------------------------- |
| repo_url（带 .git 后缀）   | 7741143 / 35ab30a / e1bb7bd |
| repo_id / project_id       | 5812713                     |
| task_id（常规扫描）        | fa026e1                     |
| source_branch / executor   | 0c4f830                     |
| 平台重扫路径保持 .git 后缀 | fb436db                     |
| PR 明细鉴权 trim 反引号    | 6eafa22                     |

PR 下载路径与扫描工具输入路径对齐（e363c05），保证重扫命中同一工作目录。

## 5. #78 落地语义对齐

- `5f6a514`：自动确认提审时申请人取 **PR 作者**、评审人取**评论者**（与插件评论场景一致），替代原先固定的机器人账号语义；
- `e27bbd3`：默认自动确认关键词与插件评论命令（`anti-poison-review-pass`）对齐，避免两套关键词。

## 6. SDK 升级与配套

- `3fcc1ae`：openlibing-common-sdk 升级 1.0.21.8；
- `d287b46`：http get retry 日志分支补测试（覆盖 diff 覆盖率门禁）；
- `f0c05c8` / `ced75a2`：retry-in-progress HTTP 错误与全局异常处理器日志降级 WARN（重试属预期路径，不应刷 ERROR 堆栈）；
- `2dfd9ff`：AGENTS 工作区指南配置中心说明 Apollo → Nacos。

## 7. 影响范围

| 模块                                       | 变更                                             |
| ------------------------------------------ | ------------------------------------------------ |
| business/service（shield / scan / review） | is_scan 生命周期、任务去重、凭证优先级、字段回填 |
| business/mapper                            | 结果分组查询恢复未过滤形态                       |
| jgit 凭证工具                              | access token 优先 + 单测                         |
| pom.xml                                    | SDK 1.0.21.8                                     |
| 全局异常处理 / http retry                  | 日志降级 WARN                                    |
| 对应测试                                   | 结果分组、凭证、retry 日志分支                   |
