# proposal：清理冗余接口调用、异常日志

- 需求名称（逐字）：`【openlibing】SRE-清理冗余接口调用、异常日志`
- 目标仓：`openlibing/openlibing-coderepo`
- 关联 Issue：openlibing/openlibing-coderepo#336（原始需求）；openlibing/openlibing-docs#224（本仓设计归档）
- 开发分支：`fix-redundant-design-sync-log`（基于 `upstream/master`）
- 变更目录：`redundant-design-sync-log-cleanup`
- 需求依据：《openlibing-coderepo 异常日志清理分析报告》（APM 近 7 天全量 error 日志 21 类逐条定位，数据窗口 2026-12-02 ~ 12-09，基线 git 6e5acbc）

## 一、需求背景

华为云 APM 异常日志聚合视图（openlibing-coderepo / default，近 7 天）共 **21 类 error 日志、54,202 条**。分析报告逐条源码定位后结论：

| 处置分组                               | 类数 | 条数   | 占比  |
| -------------------------------------- | ---- | ------ | ----- |
| 修复清零（存在代码或数据缺陷）         | 8    | 45,695 | 84.3% |
| 降级 / 豁免（正常业务或外部平台噪声）  | 10   | 8,026  | 14.8% |
| 机制治理（保留 error，优化重试与去重） | 3    | 481    | 0.9%  |

单项最大头为 `RepoServiceImpl#syncDesignProject` 401（24,627 条，占全部 error 的 45.4%）：服务间 Feign 调用不携带鉴权头，add/update-repo 无条件调用、无熔断无成功标记，形成确定性失败 × 高频调用。本地分支 `fix-redundant-design-sync-log` 已有未提交修复。

SRE 诉求有两层：

1. **清理冗余接口调用**：无变化的设计同步调用、确定性失败的重复调用，从源头消除；
2. **清理异常日志**：缺陷类清零；正常业务/外部噪声按语义降级或备注豁免；机制类保留 error 但消除重复与空转。

## 二、问题清单（21 类，按 7 天条数降序）

| #   | 异常来源                                                | 条数   | 根因摘要                                                                        | 处置      | 批次 |
| --- | ------------------------------------------------------- | ------ | ------------------------------------------------------------------------------- | --------- | ---- |
| 1   | RepoServiceImpl · syncDesignProject 401                 | 24,627 | Feign 无服务间鉴权头恒 401；add/update 无条件调用                               | 修复清零  | P0   |
| 2   | GitCode · getGitcodeRepoCollaborators 429               | 11,428 | 全局单账号 token 跨项目聚合超 50 次/分钟限流                                    | 修复      | P1   |
| 3   | NotifyConfigEventHandler · No repoInfo found            | 6,350  | selectByUrl 纯精确匹配无坐标兜底，已接入仓也 miss                               | 修复清零  | P0   |
| 4   | MergeRequestEventHandler · No repoInfo found            | 4,213  | 外部仓 webhook 事件查不到本服务仓库，静默跳过无损失                             | 降级/豁免 | P1   |
| 5   | Gitee · getGiteeRepoCollaborators 404                   | 3,376  | 公开大仓对全局 token 返回 404（防存在探测）                                     | 降级+豁免 | P1   |
| 6   | SigDefaultParamBuilder · fetchRepoDetail non-200        | 1,050  | 非 200 一律 error 且未记实际状态码                                              | 修复      | P1   |
| 7   | OpenubmcServiceImpl · getResponse 418                   | 887    | ubmc token Redis 缓存过期竞态，MQ 重试可自愈                                    | 修复      | P1   |
| 8   | Gitee · getGiteeRepoBranches IOException                | 844    | 宽 catch 混网络/5xx/解析异常且未记状态码                                        | 修复      | P2   |
| 9   | GitCode · getGiteeRepoBranches IOException              | 497    | 同 #8（代码复制改名，需一并整改）                                               | 修复      | P2   |
| 10  | GlobalExceptionHandler · PermissionException            | 408    | 业务 403 已有映射正常返回，兜底 Throwable 级别过度                              | 降级      | P1   |
| 11  | RepoSyncTaskConsumer · retry exhausted                  | 350    | SIG 确定性业务失败仍按 MAX_ATTEMPTS=3 空转重试                                  | 治理      | P2   |
| 12  | PrSyncEventHandler · JSONException                      | 126    | catch-all 解析 webhook body 失败，未记坐标与脱敏 body                           | 治理      | P2   |
| 13  | XxlJobHandler · TokenChange SQL 1292                    | 12     | token_expiration VARCHAR 格式不统一，UPDATE 恒抛 1292，过期令牌永远无法标记失效 | 必须修复  | P0   |
| 14  | RepoServiceImpl · enumerate org repos                   | 10     | SIG 全量同步瞬时失败，已有 failedLocations 保护                                 | 降级      | P2   |
| 15  | RepoSyncBatchServiceImpl · batch unfinished             | 5      | 3.6 万子任务 × 消费并发 4，30 分钟仅完成 31%                                    | 治理      | P2   |
| 16  | RepoSyncSubtaskDispatcher · wait timeout                | 5      | 与 #15 同批超时的双份留痕                                                       | 降级      | P2   |
| 17  | GlobalExceptionHandler · MethodArgumentNotValid         | 5      | 参数校验已有映射，级别过度                                                      | 降级      | P1   |
| 18  | GlobalExceptionHandler · ConstraintViolation            | 4      | Bean 校验已有映射，级别过度                                                     | 降级      | P1   |
| 19  | Github · syncGithubRepos 403                            | 3      | GitHub 速率限制，低频                                                           | 豁免      | P2   |
| 20  | GlobalExceptionHandler · MissingServletRequestParameter | 1      | 缺参已有映射，级别过度                                                          | 降级      | P1   |
| 21  | GlobalExceptionHandler · HttpRequestMethodNotSupported  | 1      | 405 已有映射，级别过度                                                          | 降级      | P1   |

## 三、处置路线图

| 阶段         | 内容                  | 涉及项                             | 预期清零条数    |
| ------------ | --------------------- | ---------------------------------- | --------------- |
| 第一批（P0） | 提交既有分支 + 修数据 | #1 #3 #13                          | 30,989（57.2%） |
| 第二批（P1） | 限流保护 + 级别矫正   | #2 #4 #5 #6 #7 #10 #17 #18 #20 #21 | 21,373（39.4%） |
| 第三批（P2） | 细化治理              | #8 #9 #11 #12 #14 #15 #16 #19      | 1,840（3.4%）   |

本期（本设计材料覆盖范围）为**第一批 P0 三项**的详细设计与任务分解；P1/P2 为概要路线，后续按批次另行开工与跟踪。

## 四、本期功能描述（第一批 P0）

### 4.1 #1 设计同步调用门控 + 失败日志分级（RepoServiceImpl）

- update 链路在 `executePostUpdateActions` 中增加「设计同步字段变化」门控：合并「库中旧值 + 本次提交值」得到有效值，与旧值比较，任一设计相关字段变化才调用 `syncDesignProject`；无变化跳过（DEBUG 留痕）。add 链路保持无条件调用。
- `syncDesignProject` catch 拆分 `FeignException` / `Exception`：401/403/429 记 WARN（含 repoId/projectId/type/status、经 `LogSanitizer` 截断的 message），其余记 ERROR（含堆栈）。
- 配套定义字段清空语义（null/空串视为清空并下发 design）、项目名比较的空值分支（不抛 NPE）、项目信息单次查询显式传参（详见 design.md 2.1）。

### 4.2 #3 通知配置事件仓库查询坐标兜底（NotifyConfigEventHandler）

- `getAccessToken` 的仓库查询从 `selectByUrl` 纯精确匹配改为 `resolveByCoordinate` 坐标兜底（对齐同工程 `MergeRequestEventHandler` 的既有实现）：URL 域名差异（gitcode.com vs atomgit.com）或 `.git` 后缀差异不再 miss 已接入仓库。
- 坐标兜底后仍未命中的（真未接入仓库）：降级为 WARN 并按仓库去重留痕（不再每 3 分钟重复 error）。

### 4.3 #13 令牌过期时间格式统一与存量清洗（XxlJobHandler / RepoInfoMapper）

- 写入侧统一 `token_expiration` 入库格式为 `yyyy-MM-dd HH:mm:ss`（Github 响应头原串、GitCode ISO_INSTANT 均归一化后再落库）。
- 定时失效 UPDATE 语句增加格式白名单过滤：仅对符合统一格式的行比较 `UTC_TIMESTAMP()`，脏格式行跳过并记 WARN 留痕，保证 SQL 不再抛 MySQL 1292。
- 提供存量清洗 SQL（一次性 UPDATE 归一化历史脏格式），过期令牌恢复「可被标记失效」能力。

## 五、验收标准

1. **#1**：仅修改非设计字段时不产生 design `update-repo` 调用；修改任一设计相关字段（含清空语义、编辑令牌）时正常调用；401/403/429 输出 WARN（含定位字段）、其他输出 ERROR（含堆栈）；APM 中 `syncDesignProject 401` 类清零。
2. **#3**：webhook 回调 URL 与库内 repoUrl 存在域名或 `.git` 后缀差异时仍能命中已接入仓库；真未接入仓库输出 WARN（去重）；APM 中 `NotifyConfigEventHandler No repoInfo found` 类清零。
3. **#13**：TokenChange 定时任务 UPDATE 不再抛 SQL 1292；存量脏格式数据完成清洗；过期令牌能被正确标记 `token_status='invalid'`。
4. **总体**：第一批合入后，APM 7 天 error 总量预期从 54,202 条降至约 23,213 条（剩余 P1 21,373 + P2 1,840）。
5. 单测覆盖门控判定、坐标兜底、格式归一化；业务仓增量行覆盖率 ≥80%。

## 六、遗留与后续批次

- **P1（第二批）**：global token 限流保护（令牌桶/池化）、GlobalExceptionHandler 兜底分级（一次清 5 项 419 条）、Gitee/GitCode 噪声降级与豁免、`fetchRepoDetail` 状态码补全、ubmc token 刷新加固。
- **P2（第三批）**：宽 catch 拆分与状态码补全（#8/#9）、SIG 确定性失败终态化（#11）、webhook body 脱敏留痕（#12）、同步批次分片与并发治理（#15/#16）、Github 403 豁免观察（#19）。
- **长期**：#1 的根因是服务间鉴权缺失（网关侧透传用户 token 或配置服务账号），门控只是止血；令牌治理依赖 #13 修复后生效。
- 服务间鉴权、重试/退避/fallback、鉴权协议与令牌逻辑修改均不在本期范围。
