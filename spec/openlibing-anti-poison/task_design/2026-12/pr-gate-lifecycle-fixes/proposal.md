# PR 门禁生命周期修复（pr-gate-lifecycle-fixes）

## 背景

#78「PR 评论触发机器人自动确认」已于 12 月上旬在 master 落地（申请人=PR 作者、评审人=评论者的语义对齐，`5f6a514` / `e27bbd3`），落地联调中暴露出 PR 门禁扫描链路的一批**生命周期与任务记录**问题，集中于 12 月修复并汇总归档于本 spec：

1. **is_scan 语义不一致**：PR 门禁主任务与规则子任务在 `is_scan` 字段上生命周期不统一，结果分组查询按 is_scan 过滤时反复摆动（排除规则记录 → revert → 再排除 → 最终放弃查询侧过滤）。
2. **任务记录重复**：PR 触发扫描会插入第二条任务记录而非复用初始记录，导致结果分组出现重复行。
3. **任务记录字段缺失**：初始 PR 任务记录缺 repo_url / repo_id / project_id / task_id / source_branch / executor，明细鉴权与平台重扫路径取不到凭证与上下文。
4. **repo url 形态不一**：PR 任务记录存 repo url 丢 `.git` 后缀、PR 明细鉴权未 trim 反引号，与扫描工具输入路径不对齐，导致命中失败。

关联业务 Issue：https://gitcode.com/openlibing/openlibing-anti-poison/issues/78
关联业务 PR：https://gitcode.com/openlibing/openlibing-anti-poison/pull/167（dsq-20261203，进行中）

> 范围边界：
>
> - #78 接口设计已由 [2026-11/78-pr-auto-confirm](../2026-11/78-pr-auto-confirm/proposal.md) 归档，本 spec 只补充其落地实现与联调修复；
> - solveCount 统计、is_pass 翻转、auditRevoke 端点、规则 lookup 去重已由 [2026-12/81-fix-gate-shield-statistics](../81-fix-gate-shield-statistics/proposal.md) 归档（PR !163），不重复。

## 需求范围

- **PR #167（进行中）**：is_scan 一致生命周期；PR 结果分组放弃查询侧 is_scan 过滤；复用初始任务记录（去重）；SDK 升级 1.0.21.8；日志降级（retry-in-progress HTTP 错误、全局异常处理器 → WARN）；http get retry 日志分支测试；AGENTS 指南 Apollo → Nacos。
- **master 已合入（12 月）**：
  - 门禁修复：文件存在时 gate 不再静默通过；
  - 凭证链路：PR 扫描优先项目级 gitcode token（其次平台配置）；pullPr / pullGiteeVersion 凭证优先 access token（其次 password）；git 凭证取自项目公共账号表；
  - 任务记录健壮性：backfill repo_url / repo_id / project_id / task_id / source_branch / executor 至初始 PR 任务记录；repo url 统一带 `.git` 后缀；PR 明细鉴权 trim 反引号；
  - 路径对齐：PR 下载路径与扫描工具输入路径对齐；
  - 规则元数据：lookup 为空时保留扫描明细（不丢行）；
  - #78 落地：自动确认申请人/评审人语义对齐 + 默认关键词与插件评论命令对齐；
  - 安全整改：bandit B404/B603 误报消音、移除 actuator shutdown 端点暴露；
  - 测试：pullGiteeVersion / pullPr 凭证单元测试。

## 验收标准

- [x] PR 触发重扫不产生第二条任务记录（复用初始记录）
- [x] PR 结果分组查询与业务过滤后列表一致，无重复行
- [x] is_scan 字段在任务写入/更新全链路语义一致
- [x] 项目级 token 缺失时回退平台配置，access token 缺失时回退 password，扫描可正常拉取 PR
- [x] 初始 PR 任务记录含 repo_url(.git) / repo_id / project_id / task_id / source_branch / executor
- [x] 评论 `anti-poison-review-pass` 关键词触发自动确认，申请人=PR 作者、评审人=评论者
- [ ] PR #167 合入 master + CI 流水线全绿（待评审合入）
