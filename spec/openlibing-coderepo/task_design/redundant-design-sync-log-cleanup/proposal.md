# proposal：清理冗余接口调用、异常日志

- 需求名称（逐字）：`【openlibing】SRE-清理冗余接口调用、异常日志`
- 目标仓：`openlibing/openlibing-coderepo`
- 关联 Issue：openlibing/openlibing-coderepo#336（原始需求）；openlibing/openlibing-docs#224（本仓设计归档）
- 开发分支：`fix-sig-sync-retry`（基于 `upstream/master` 新建；旧分支 `fix-redundant-design-sync-log` 承载的 #1 门控改动按终裁不再提交）
- 变更目录：`redundant-design-sync-log-cleanup`
- 需求依据：《openlibing-coderepo 异常日志清理分析报告》（APM 近 7 天 21 类 error 日志 54,202 条逐条源码定位，数据窗口 2026-12-02 ~ 12-09，基线 git 6e5acbc）与 2026-12-11 用户终裁（覆盖此前 P0/P1/P2 分批方案）

## 一、需求背景与终裁口径

华为云 APM 异常日志聚合视图（openlibing-coderepo / default，近 7 天）共 **21 类 error 日志、54,202 条**。分析报告逐条源码定位后，2026-12-11 用户对全部 21 项作出终裁：

| 终态分组                                | 项数 | 条数   | 占比  | 说明                                                     |
| --------------------------------------- | ---- | ------ | ----- | -------------------------------------------------------- |
| 实施（本期唯一动代码项）                | 1    | 350    | 0.7%  | #11 SIG 确定性业务失败不空转重试，仅动重试逻辑           |
| bug · 转 issue 跟踪（不动代码）         | 1    | 6,350  | 11.7% | #3 通知配置漏发通知 → issue #349                         |
| bug · 专人修复中（不动代码）            | 1    | 12     | <0.1% | #13 令牌过期时间格式 → issue #347                        |
| 不修复 · 备注（白名单责任在设计服务侧） | 1    | 24,627 | 45.4% | #1 设计服务未将相关路径加入 JWT 白名单，责任在设计服务侧 |
| 清除 · 不动代码                         | 17   | 22,863 | 42.2% | 其余 17 项按报告逐项裁决关闭，代码与业务逻辑一律不动     |

终裁要点（2026-12-11 用户口径）：

1. **#11 是唯一动逻辑项，且仅对重试部分动**：SIG 仓库录入确定性业务失败不空转重试、直接进终态；日志级别及其余逻辑一律不动（终态仍按现状打 error，APM error 条数不因此下降，收益是消除每次失败 ×3 的空转重投与 10s/60s 延迟等待）。
2. **#1 不修复**：根因是设计服务未将 `/project/add-repo`、`/project/update-repo` 加入 JWT 白名单（`user-context.excluded-paths`），责任在设计服务侧，本仓仅备注留痕。
3. **#3 是 bug**：已提 issue openlibing/openlibing-coderepo#349 跟踪（标签 ai-assisted / type/bug / priority-high，负责人待指定）。
4. **#13 是 bug**：专人修复中，对应 issue openlibing/openlibing-coderepo#347（令牌过期时间字段两种格式落库，xxl-job 判定过期令牌时 SQL 报错）。
5. **其余 17 项标记清除**：不动代码、业务逻辑。

SRE 诉求两层——清理冗余接口调用（无变化调用、确定性失败的空转重投）与清理异常日志（缺陷清零、噪声降级、机制优化）——终裁后本期收敛为 #11 的空转重试消除。APM error 不因本轮清零，目标是 21 项逐项裁决关闭、每项有明确去向。

## 二、终态裁决记录（21 类，2026-12-11 用户裁决）

| #   | 异常来源                                                | 条数   | 终态（12-11 裁决）    | 依据 / 去向                                                     |
| --- | ------------------------------------------------------- | ------ | --------------------- | --------------------------------------------------------------- |
| 1   | RepoServiceImpl · syncDesignProject 401                 | 24,627 | 不修复 · 备注         | 设计服务侧将两个接口路径加入 JWT 白名单后自愈，责任在设计服务侧 |
| 2   | GitCode · getGitcodeRepoCollaborators 429               | 11,428 | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 3   | NotifyConfigEventHandler · No repoInfo found            | 6,350  | bug · 转 issue        | openlibing-coderepo#349 跟踪（负责人待指定）                    |
| 4   | MergeRequestEventHandler · No repoInfo found            | 4,213  | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 5   | Gitee · getGiteeRepoCollaborators 404                   | 3,376  | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 6   | SigDefaultParamBuilder · fetchRepoDetail non-200        | 1,050  | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 7   | OpenubmcServiceImpl · getResponse 418                   | 887    | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 8   | Gitee · getGiteeRepoBranches IOException                | 844    | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 9   | GitCode · getGiteeRepoBranches IOException              | 497    | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 10  | GlobalExceptionHandler · PermissionException            | 408    | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 11  | RepoSyncTaskConsumer · retry exhausted                  | 350    | **实施 · 仅重试逻辑** | **本期唯一动代码项**，详见 design.md                            |
| 12  | PrSyncEventHandler · JSONException                      | 126    | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 13  | XxlJobHandler · TokenChange SQL 1292                    | 12     | bug · 专人修复        | openlibing-coderepo#347 修复中                                  |
| 14  | RepoServiceImpl · enumerate org repos                   | 10     | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 15  | RepoSyncBatchServiceImpl · batch unfinished             | 5      | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 16  | RepoSyncSubtaskDispatcher · wait timeout                | 5      | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 17  | GlobalExceptionHandler · MethodArgumentNotValid         | 5      | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 18  | GlobalExceptionHandler · ConstraintViolation            | 4      | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 19  | Github · syncGithubRepos 403                            | 3      | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 20  | GlobalExceptionHandler · MissingServletRequestParameter | 1      | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |
| 21  | GlobalExceptionHandler · HttpRequestMethodNotSupported  | 1      | 清除 · 不动代码       | 终裁逐项裁决关闭（归档依据：分析报告 §3/§4）                    |

## 三、本期功能描述（#11：SIG 同步子任务重试逻辑改造）

REPO_IMPORT 子任务（SIG 仓库录入）的**确定性业务失败**——`importSigRepoForTask` 两条分支的入库失败均属此类：非 byJob 分支经 `addRepoInfo` 返回非 ok 抛 `IllegalStateException("sig 仓库录入失败：…")`（RepoServiceImpl.java:5413），byJob 分支（XxlJob 触发）经 `importSigRepoByJob` 低层入库返回非 ok 抛 `IllegalStateException("sig 仓库低层入库失败：…")`（:4713）（仓库已存在双写竞态、参数非法、别名冲突等；行号按实施基线 `a6963d00`，全链路可达性核对见 design.md 1.2）——重试必然同因失败。但 MQ 消费侧 `RepoSyncTaskConsumer#handleFailure` 对全部异常无差别计数重试：未达 `MAX_ATTEMPTS=3` 即重投延迟队列（第一次 10s、第二次 60s），空转 2 次后才进终态。

本期在 `handleFailure` 入口增加确定性失败判定（REPO_IMPORT 子任务 && `IllegalStateException`）：命中即直接走与「重试耗尽」完全一致的终态路径（进度/批次按失败登记 + 终态日志），不投递重试队列。**日志级别、文案、告警标识及其余全部逻辑一律不动**；判定未命中（非确定性异常）时原重试路径逐字不变。

边界说明（2026-12-11 裁决）：录入前置的访问权校验（`checkRepoAccess`）会把少量平台瞬时故障（429/5xx，须先穿透 3 次内部退避重试）软化为用户可读文案后按非 ok 返回，同样以 ISE 形态到达消费侧。已裁决接受该瞬时尾巴按当轮终态处理（SIG 同步为周期任务，下轮重新发现并重发该仓库自愈），判定不细分、`RepoServiceImpl` 一律不动。详见 design.md 1.2 与 2.6。

详见 design.md 第 2 节。

## 四、验收标准

1. SIG 仓库录入确定性业务失败（REPO_IMPORT + IllegalStateException）**单次执行即进终态**：不投递重试队列、无 10s/60s 延迟重投；APM 按该 traceId 检索不再出现 attempt=2/3 的重复消费。
2. 终态日志仍为 ERROR 级别（`exhausted` 文案与 `SyncLogTag.ERROR` 告警标识不变），error 条数不因本改动下降——符合终裁口径，收益是消除空转。
3. 非 `IllegalStateException` 异常与 REPO_IMPORT 以外子任务的重试行为不变：attempt 递增、10s/60s 双延迟重投、耗尽后终态（REPO_IMPORT 被访问权校验软化为 ISE 的平台瞬时尾巴按裁决当轮终态、下轮自愈，不属本条范围）。
4. 项目限流（RateLimitException）路径不受影响：仍走项目熔断 + 不耗 attempt 的 60s 重投。
5. 批次与进度计数在确定性终态后正确归零（与耗尽终态一致），批次不悬挂。
6. 单测覆盖判定分支、终态登记与原重试路径回归；业务仓增量行覆盖率 ≥80%。

## 五、闭环陪跑与遗留（均不动代码）

- **#349**（#3 通知配置漏发通知 bug）：issue 已创建，负责人待指定（防撞车）；修复由该 issue 单独跟踪，不在本分支。
- **#347**（#13 token_expiration 两种格式落库 bug）：专人修复中，修复合入后 APM 该类清零。
- **#1 设计同步 401**：设计服务侧将 `/project/add-repo`、`/project/update-repo` 加入 JWT 白名单后自愈；本仓备注留痕、不修复。旧开发分支上的 #1 门控改动不再提交。
- **17 项清除项**：以本 proposal 第二节终态裁决记录与《异常日志清理分析报告》§3 终态列为归档依据，后续 APM 巡检如复发再逐项重开。
