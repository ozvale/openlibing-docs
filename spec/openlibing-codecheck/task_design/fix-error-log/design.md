# codeCheck 服务 ERROR 日志清理 — 详细设计

| 项目     | 内容                                                                                                                                                                                                         |
| -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 需求名称 | codeCheck 服务 ERROR 日志清理：让 error 反映真正的系统级异常，确保指标看板「服务日志报错详情(24小时)」不失真                                                                                                 |
| 需求来源 | [user-request-desc.md](./user-request-desc.md)（背景、目标、两阶段流程、硬约束）                                                                                                                             |
| 涉及仓   | openlibing-codecheck（唯一代码改动仓）；openlibing-docs（本设计与策略清单归档）；指标看板（消费方，无改动）                                                                                                  |
| 数据来源 | [APM_异常_2026-12-14_1797212290189.csv](./APM_异常_2026-12-14_1797212290189.csv)（2026-11-14 ~ 2026-12-14 共 30 天导出，38 行含表头）                                                                        |
| 设计基线 | [error日志清理策略清单_2026-12-14.xlsx](./error日志清理策略清单_2026-12-14.xlsx)（30 天 37 类聚合 + 人工复核版）为**唯一权威**；本文为其工程化落地设计（v1，2026-12-15），与清单冲突时以清单人工复核结论为准 |
| 实施分支 | openlibing-codecheck `fix-error-log-warn`（基于 origin/master aa132743）；逐条修改点回溯记录见清单「修改点记录」列                                                                                           |
| 设计评审 | [design-review.html](./design-review.html)（与本文同步，评审拍板用；冲突时以本文为准）                                                                                                                       |

---

## 1. 目标与处理理念

**目标**：让 error 反映真正的系统级异常，确保指标不失真。指标看板将对接「服务日志报错详情(24小时)」指标（记录服务 24 小时内 error 级告警），现状 30 天 196,520 条 ERROR 中仅约 0.6% 为真系统级异常，指标严重失真。

四条处理理念（需求原文裁决原则，与 24h 版清单口径一致、全部沿用）：

| #   | 理念                            | 落地动作                                                         |
| --- | ------------------------------- | ---------------------------------------------------------------- |
| 1   | 系统级异常，该报错报错          | 保留 ERROR（DB 故障、外部依赖连通故障、非预期内部异常等）        |
| 2   | 代码 bug 导致的异常，该修修复   | 修复缺陷本身，日志级别随根因归类；修复后日志自然消失             |
| 3   | 用户入参/数据态异常，该降级降级 | `log.error` → `log.warn`（含上下文补齐），业务分支与返回值不变   |
| 4   | error 重复打印，需处理          | 按调用链路（§4 链路 A-H）分层分级/去重，同一根因不再打多层 ERROR |

**硬约束（需求原文）**：修复代码不能改变原业务逻辑、不改变对外接口响应结构/响应码与任务状态机（回滚、重试语义不变）；仅日志级别、日志消息与防御性判空允许调整；涉及行为修正的改逻辑标注 5 处（#29 记账部分 / #30 / #32 / #33 / #36）单独标注并经人工复核；#8 为 DDL 容量变更（明细口径标注「否」），因涉及表结构变更一并列入重点复核（§7）。

## 2. 数据画像（30 天窗口）

| 指标                          | 数值                                       |
| ----------------------------- | ------------------------------------------ |
| ERROR 总条数（30 天）         | 196,520                                    |
| 聚合类别数（组件类名 × 消息） | 37                                         |
| 日均 ERROR 条数               | ≈6,551                                     |
| 修复后预计剩余（30 天）       | ≈1,095 条（≈36.5 条/日，均为真系统级异常） |
| **预计降噪幅度**              | **≈99.4%**                                 |

- **Top2 占 71.6%**：#1 `getLoginEmailByToken` 非 2xx（81,298，41.4%，token 失效兜底路径）+ #2 `RestCodeCheckUtil "Execute error"`（59,287，30.2%，CodeArts 4xx 业务响应）——两处均为「已有兜底/业务态响应被按 ERROR 打印」，是指标失真主因；
- 修复策略分布：

| 策略大类                       | 类别数 | 30 天条数 | 说明                                            |
| ------------------------------ | ------ | --------- | ----------------------------------------------- |
| 降级为 WARN                    | 8      | 106,540   | 用户输入/数据态/预期分支，业务已有兜底          |
| 分级处理（按状态码）           | 3      | 67,734    | CodeArts 4xx→WARN，401/403/5xx 保留 ERROR       |
| 分级处理（按根因）             | 3      | 17,426    | 解包异常按真实根因归类（ExecutionException 等） |
| 统一方案（客户端异常 handler） | 9      | 2,255     | GlobalExceptionHandler 客户端异常族统一 WARN    |
| 修复代码 Bug                   | 5      | 1,470     | 修复缺陷本身，日志随之消失                      |
| 保留 ERROR（真系统异常）       | 9      | 1,095     | 网络/DNS/超时/Mongo/xxl-job 连通等真实故障      |

## 3. 定性口径（唯一裁决基准，与需求理念逐条对应）

| 定性分类                                                    | 判定标准                                                                                                                                                                                  | 日志动作             | 30 天量（占比）                                         |
| ----------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------- | ------------------------------------------------------- |
| 系统级异常（保留 ERROR）                                    | DB 故障、外部依赖连通故障（DNS/超时/xxl-job admin）、非预期内部异常                                                                                                                       | 保留 ERROR，触发告警 | 1,095（0.6%）                                           |
| 代码 Bug（修复代码）                                        | 缺判空致 NPE、二次 insert 必然失败、SQL 构造缺陷等逻辑缺陷                                                                                                                                | 修复缺陷；级别随根因 | 1,470（0.7%）                                           |
| 用户输入/数据问题（降级 WARN）                              | 请求参数缺失/格式错、无效 uuid、repoUrl 无法解析、SARIF 格式非法、数据关联缺失（已有校验/兜底分支）                                                                                       | `error` → `warn`     | ≈108,795（55.4%；降级 WARN 106,540 + 客户端统一 2,255） |
| 外部 API 业务响应（按状态码分级）                           | CodeArts 4xx 业务响应（如「任务尚未检查」）→ WARN；401/403 凭证类与 5xx → 保留 ERROR                                                                                                      | 按状态码分级         | 67,734（34.5%）                                         |
| 混合定性（按根因解包后归入上述各类，以用户输入/数据态为主） | `ExecutionException` 等包装异常解包后按真实根因归类：数据/配置缺失 → 用户输入/数据（WARN），未知异常 → 系统级（ERROR）；构成：#4 包装异常解包 17,262 + #14 入参校验 104 + #16 消费兜底 60 | 解包后按根因分级     | 17,426（8.9%）                                          |
| 重复打印（链路去重）                                        | 同一根因沿调用链多层打印（非独立定量维度，同一事件的多层 ERROR 已计入上述各类）                                                                                                           | 分层分级后自然去重   | —                                                       |

五类可量化行合计 196,520（1,095 + 1,470 + 108,795 + 17,426 + 67,734），与总量对平；「重复打印」为消除维度而非独立归类。

## 4. 重复打印链路（8 条，修复要点）

| 链路 | 触发条件                                                                                 | ERROR 打印点（30 天量）                                                                                                | 修复要点                                                                                    |
| ---- | ---------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| A    | 华为云 400「任务尚未检查」（全量 3 层 / 增量 4 层）                                      | ① RestCodeCheckUtil:612/665（59,287）② getTaskSummary:377 ③ SaveFullTaskResult:246（3,788）/ SaveIncTaskResult:618+508 | ②③按 4xx 业务码降 WARN，①按状态码分级；任务状态回滚与重试语义不变                           |
| B    | 创建检查任务失败（3 层），失败仓每日反复重试                                             | ① RestCodeCheckUtil:611/619 ② createCodeCheckTask:171-176 ③ ScheduleDelegateImpl:1647（4,659）                         | ①②按状态码分级/去重，③降 WARN 作汇总行；同一失败不再打 3 层 ERROR                           |
| C    | PR auto-fix 入库失败（`pre_commit_record.log` TEXT 65535 字节超长，MysqlDataTruncation） | ① PipelineDelegateImpl:145（1,462）② PipelineDelegateImpl:105 外层                                                     | 根因确认为列容量：DDL `log` TEXT→MEDIUMTEXT（§6.7）；「唯一键冲突二次 insert」假设作废      |
| D    | SARIF 解析失败双打（SARIF 内容非法 / OBS 下载失败）                                      | ① SarifParseServiceImpl:329（WARN，底层）② :209（ERROR，包装消息重复携带原始报文）（155）                              | 上层降 WARN 并与底层合并为一条，原始报文只出现一次                                          |
| E    | 静态告警 repoUrl 解析失败双打（外部系统输入无法识别）                                    | ① StaticAlarmReceiveServiceImpl:161（ERROR）② :95（WARN，上层）（111）                                                 | ①降 WARN（含 repoUrl/pipelineId/obsUrl）；②保留；双 WARN 重复量小，彻底去重二选一（复核定） |
| F    | 规则集同步每日重复 + 超时误记成功                                                        | ① RuleSetScheduleTask:803 ExecutionException（17,262）② :831 TimeoutException（3）                                     | ①解包 cause 分级；②级别保留，但超时不写入已处理集合（行为修正，单独复核 §7）                |
| G    | 消费者 [ALERT] 与内部 catch 双打                                                         | ① CodeCheckEventConsumer:71/112（60）                                                                                  | 根因为 BusinessException(4xx) → WARN；其余保留 [ALERT] ERROR 告警语义                       |
| H    | CheckboardRepoAccessHelper 多入口重复（无效 uuid）                                       | ① :279（608，原日志不带 uuid 无法定位）                                                                                | 降 WARN + 补 uuid（LogSanitizer.sanitize）；同文件 290/299/309 同款一并处理                 |

## 5. 修复策略总表（37 项全量，人工复核口径）

| #   | 组件（类名缩写）              | 异常/消息                               | 30 天次数 | 占比  | 问题定性                            | 修复策略               | 改业务逻辑   | 预计消除 | 人工复核   |
| --- | ----------------------------- | --------------------------------------- | --------- | ----- | ----------------------------------- | ---------------------- | ------------ | -------- | ---------- |
| 1   | PipelineDelegateImpl          | Call to get user login & email failed   | 81,298    | 41.4% | 降级路径（已有兜底）                | 降级为 WARN            | 否           | 81,298   | 采纳       |
| 2   | RestCodeCheckUtil             | Execute error（CodeArts 非 2xx）        | 59,287    | 30.2% | 外部 API 业务响应                   | 分级处理(按状态码)     | 否           | 59,287   | 采纳       |
| 3   | SaveIncTaskResult             | getTaskRuleSets repo id is null         | 24,304    | 12.4% | 数据状态问题（预期分支）            | 降级为 WARN            | 否           | 24,304   | 采纳       |
| 4   | RuleSetScheduleTask           | Repo {id} process failed（包装异常）    | 17,262    | 8.8%  | 混合（数据/配置缺失为主）           | 分级处理(按根因)       | 否           | 17,262   | 采纳       |
| 5   | ScheduleDelegateImpl          | create error: gitUrl…                   | 4,659     | 2.4%  | 外部 API 响应 + 链路重复（第 3 层） | 分级处理(按状态码)     | 否           | 4,659    | 采纳       |
| 6   | SaveFullTaskResult            | 链路 A 第 3 层（defects-summary 400）   | 3,788     | 1.9%  | 外部 API 业务响应                   | 分级处理(按状态码)     | 否           | 3,788    | 采纳       |
| 7   | GlobalExceptionHandler        | MissingServletRequestParameterException | 1,932     | 1.0%  | 用户输入问题                        | 统一方案(客户端异常)   | 否           | 1,932    | 采纳       |
| 8   | PipelineDelegateImpl          | DataIntegrityViolation（log 列超长）    | 1,462     | 0.7%  | 存储容量缺陷（DDL 缺陷）            | 修复代码 Bug（DDL）    | 否           | 1,462    | 采纳       |
| 9   | RestCodeCheckUtil             | UnknownHostException                    | 1,038     | 0.5%  | 系统级异常（外部依赖故障）          | 保留 ERROR             | 否           | 0        | 采纳       |
| 10  | CheckboardRepoAccessHelper    | Failed to query task details by uuid    | 608       | 0.3%  | 调用方输入问题（无效 uuid）         | 降级为 WARN            | 否           | 608      | 采纳       |
| 11  | SarifParseServiceImpl         | Failed to download or parse SARIF       | 155       | 0.1%  | 用户/上游数据问题（双打）           | 降级为 WARN + 去重     | 否           | 155      | 采纳       |
| 12  | GlobalExceptionHandler        | HttpMediaTypeNotSupportedException      | 119       | 0.1%  | 用户输入问题                        | 统一方案(客户端异常)   | 否           | 119      | 采纳       |
| 13  | StaticAlarmReceiveServiceImpl | Failed to parse repoUrl                 | 111       | 0.1%  | 用户输入问题（双打）                | 降级为 WARN            | 否           | 111      | 采纳       |
| 14  | PipelineDelegateImpl          | IllegalArgumentException（auto-fix）    | 104       | 0.1%  | 用户输入问题                        | 分级处理(按根因)       | 否           | 104      | 采纳       |
| 15  | GlobalExceptionHandler        | HttpRequestMethodNotSupportedException  | 103       | 0.1%  | 用户输入问题                        | 统一方案(客户端异常)   | 否           | 103      | 采纳       |
| 16  | CodeCheckEventConsumer        | [ALERT] 消费兜底                        | 60        | 0.0%  | 系统级兜底（部分重复+数据问题）     | 分级处理(按根因)       | 否           | 60       | 采纳       |
| 17  | PipelineDelegateImpl          | Get user login & email failed（NPE 族） | 47        | 0.0%  | 兜底分支（解析健壮性）              | 降级为 WARN            | 否           | 47       | （复核中） |
| 18  | GlobalExceptionHandler        | StreamReadException                     | 25        | 0.0%  | 用户输入问题                        | 统一方案(客户端异常)   | 否           | 25       | （复核中） |
| 19  | GlobalExceptionHandler        | NoResourceFoundException                | 24        | 0.0%  | 调用方输入（无效路径/爬虫）         | 统一方案(客户端异常)   | 否           | 24       | （复核中） |
| 20  | GlobalExceptionHandler        | HttpMessageNotReadableException         | 21        | 0.0%  | 用户输入问题                        | 统一方案(客户端异常)   | 否           | 21       | （复核中） |
| 21  | XxlJobRemotingUtil            | Connect timed out（admin 连通）         | 19        | 0.0%  | 系统级异常（外部组件连通性）        | 保留 ERROR（运维排查） | 否           | 0        | （复核中） |
| 22  | SuppressionScanServiceImpl    | Failed to fetch PR files                | 16        | 0.0%  | 系统级异常（上下文缺失）            | 保留 ERROR + 补上下文  | 否           | 0        | （复核中） |
| 23  | GlobalExceptionHandler        | DatabindException                       | 16        | 0.0%  | 用户输入问题                        | 统一方案(客户端异常)   | 否           | 16       | （复核中） |
| 24  | SecurityHelper                | plaintext/ciphertext is null            | 15        | 0.0%  | 数据状态问题                        | 降级为 WARN            | 否           | 15       | （复核中） |
| 25  | GlobalExceptionHandler        | InvalidFormatException                  | 13        | 0.0%  | 用户输入问题                        | 统一方案(客户端异常)   | 否           | 13       | （复核中） |
| 26  | RestCodeCheckUtil             | SocketTimeoutException                  | 7         | 0.0%  | 系统级异常（外部依赖）              | 保留 ERROR             | 否           | 0        | （复核中） |
| 27  | ExcelReportImpl               | UncategorizedMongoDbException           | 5         | 0.0%  | 系统级异常（真实）                  | 保留 ERROR             | 否           | 0        | （复核中） |
| 28  | RestCodeCheckUtil             | ConnectTimeoutException                 | 5         | 0.0%  | 系统级异常（外部依赖故障）          | 保留 ERROR（去重增强） | 否           | 0        | （复核中） |
| 29  | RuleSetScheduleTask           | TimeoutException（60s）                 | 3         | 0.0%  | 系统级异常 + 超时记账缺陷           | 保留 ERROR + 修记账    | 记账部分：是 | 0        | （复核中） |
| 30  | GitCodePlate                  | getParamModel 未判空 NPE                | 3         | 0.0%  | 代码健壮性缺陷（未判空）            | 修复代码 Bug（判空）   | 是           | 3        | （复核中） |
| 31  | GlobalExceptionHandler        | MismatchedInputException                | 2         | 0.0%  | 用户输入问题                        | 统一方案(客户端异常)   | 否           | 2        | （复核中） |
| 32  | GlobalExceptionHandler        | MybatisPlusException                    | 2         | 0.0%  | 疑似代码 Bug（待排查）              | 修复代码 Bug           | 是           | 2        | （复核中） |
| 33  | GlobalExceptionHandler        | NullPointerException                    | 2         | 0.0%  | 代码 Bug（待排查）                  | 修复代码 Bug           | 是           | 2        | （复核中） |
| 34  | ProblemshieldDelegateImpl     | （盾同步失败消息）                      | 2         | 0.0%  | 用户输入问题                        | 降级为 WARN            | 否           | 2        | （复核中） |
| 35  | GitCodeHelper                 | getPrDetail 超时（低频）+ 文案缺陷      | 1         | 0.0%  | 系统级异常 + 文案缺陷               | 保留 ERROR + 修文案    | 否           | 0        | （复核中） |
| 36  | GlobalExceptionHandler        | SQLSyntaxErrorException                 | 1         | 0.0%  | 代码 Bug（SQL 构造缺陷，待排查）    | 修复代码 Bug           | 是           | 1        | （复核中） |
| 37  | GlobalExceptionHandler        | MongoQueryException                     | 1         | 0.0%  | 系统级异常（真实）                  | 保留 ERROR             | 否           | 0        | （复核中） |

> 注：#1-#16 已人工复核「采纳」（2026-12-14）；#17-#37 复核进行中，策略与 24h 版/30 天版分析一致（开发可先行，以复核结论为准）。**修复后剩余 1,095 条/30 天构成**：RestCodeCheckUtil 网络异常族 1,050（UnknownHost 1,038 + SocketTimeout 7 + ConnectTimeout 5，DNS/连通故障，运维修复后可再降）+ XxlJob admin 19 + SuppressionScan 16 + MongoDB 真故障 6 + GitCode 超时 1 + RuleSet 超时 3；另有待排查 Bug 告警 5 条（#32/#33/#36，修复后消失）。

## 6. 分组件修复设计

### 6.1 RestCodeCheckUtil（CodeArts API 统一封装，链路 A/B 主战场）

- **按状态码分级（#2，消除链路 A/B 第 1 层）**：新增私有方法 `logNonSuccessResponse`（:685-700），`signAndExecute` / `signAndExecuteWithException` 非 2xx 分支统一走该方法——**HTTP 4xx（除 401/403 鉴权类）记 WARN，401/403/5xx/未知记 ERROR**，消息统一携带 HTTP Status 便于归因；`getTaskProgress` 等业务码分支（code=400/429）同步引入 `logByBusinessCode` 同款分级；
- **状态码语义不变**：`resultMap` code 组装、`BusinessException(errorMsg, code)` 抛出、上层业务分支完全不变（仅日志级别/消息变化）；
- **创建任务链路去重（#5b）**：`createCodeCheckTask` / `runCodeCheckTask` 内部 171-177/217-220 两处 `error` 降 `warn`（同链路只保留层 1 一条分级记录）；
- **网络异常族（#9/#26/#28）**：级别保留 ERROR；增强——底层 `sign request error` 消息补充请求 URL（含 host）；同链路调用方等 7 处（runCodeCheckTask / getProjectRuleSets / updateTaskRuleSet / createRuleSet 等，逐处见清单修改点记录）重复 ERROR 降 WARN，底层保留一条。

### 6.2 GlobalExceptionHandler（客户端异常统一降级，覆盖 9 类 #7/12/15/18-20/23/25/31）

- 新增专用 `@ExceptionHandler` 方法 `clientRequestException`，覆盖 10 类客户端异常：`MissingServletRequestParameterException` / `MethodArgumentTypeMismatchException` / `HttpMessageNotReadableException` / `HttpRequestMethodNotSupportedException` / `HttpMediaTypeNotSupportedException` / `NoResourceFoundException` / `StreamReadException` / `MismatchedInputException` / `InvalidFormatException` / `DatabindException` → `LOGGER.warn("client request failure, request={}, msg={}")`（不打全栈）；
- 响应等价性：原全局兜底逻辑抽为私有方法 `resolveDataResult` + `unwrapCause`（逐行等价，含 cause 解包与 ErrorCode 映射、BusinessException→warn、MethodArgumentNotValid→4010103 等既有分支），**所有异常的响应码与响应结构与改动前完全一致**；
- NPE / MybatisPlusException / SQLSyntaxErrorException 仍走通用兜底（保留 ERROR，待按堆栈排查修复，见 §7）；MongoQueryException 属真系统异常，保留 ERROR 不修改（见 §8）。

### 6.3 任务结果同步链路（链路 A 第 2/3 层 + 链路 F）

- **SaveFullTaskResult（#6）**：`handleBusinessExceptionAndRollback` 非 429 分支按 `e.getCode()` 分级——4xx 业务码（如 400 任务尚未检查）→ WARN；5xx 及其他 → 保留 ERROR；`updateProcessStatusOne`（任务置 3 失败）逻辑不变且只调用一次；
- **SaveIncTaskResult（#3/#6b）**：`getCodeCheckResultSummaryVo` 非 429/非 504 分支同款分级，重抛 `BusinessException` 的 code/message 拼装不变；`saveResult`（:557-569）对 `code==50002 && message=="repo id is null"`（数据状态）→ `log.warn("no repo bound to parentTaskId={}, skip task rule set enrichment", LogSanitizer…)`，其余失败（含 "The query fails"=华为云 API 真故障、50001）保留 ERROR——该 ERROR 是底层 `getTaskRuleSets`（降 INFO）失败后的唯一 error 级记录，避免掩盖真实故障；
- **RuleSetScheduleTask（#4）**：`submitBatch` catch（:801-813）解包 `ExecutionException.getCause()` 后按真实根因分级：`IllegalArgumentException`/`IllegalStateException`（projectId/账号缺失，数据配置问题，processRepoRuleSet:843/850 已有带上下文 WARN）→ WARN；其余未知异常保留 ERROR 并打印解包后真实根因堆栈（不再只显示包装层）；
- **ScheduleDelegateImpl（#5a）**：`createFullTask`（:1645-1650）`log.error`→`log.warn`（消息不变，含 gitUrl/branch，作为汇总定位行）。

### 6.4 PR auto-fix 链路（PipelineDelegateImpl）

- **#1（最大噪音源）**：`getLoginEmailByToken` 非 2xx 分支（:368-374）`log.error`→`log.warn` 并补上下文 `repoType`、`httpStatus(response.code())`；吞异常降级返回 `defaultLoginEmail()` 的逻辑与返回值完全不变。治本项（`getAutoFormatRepoAccessToken` 兜底链持续返回失效 token）单独跟进，不在本次日志治理范围；
- **#14**：`prCodeAutoFix` catch（:144-154）拆分——新增 `catch (IllegalArgumentException e)` → `log.warn("PR code auto fix failed, prId: {}, reason: {}")`（webhook 外部输入 CommandArgSanitizer 白名单校验失败属调用方输入问题）；其余异常保留原 `log.error`（带堆栈）；两个分支的 `entity.setLog` 与二次 insert 逻辑完全一致；
- **#17**：`getLoginEmailByToken` catch NPE 族（:387-390）同款降 WARN 补 `repoType`（保留堆栈 e）；NPE 具体根因（响应解析路径）另行排查。

### 6.5 消费者与告警链路

- **CodeCheckEventConsumer（#16）**：inc（:70-87）/full（:121-138）两处 `[ALERT]` catch 分级——沿 cause 链查到 `BusinessException` 且 code 为 4xx → `log.warn`（[ALERT] 消息与堆栈不变）；其余保留 `log.error` 告警语义。新增私有方法 `findRootBusinessException`（:146-165，cause 链解包，不引入 commons-lang3 依赖）；RabbitListener 消息确认/重试行为完全不变；
- **SarifParseServiceImpl（#11，链路 D 去重）**：同一失败 URL 由 2 条（WARN+ERROR、原始报文 ×2）合并为 1 条——上层 `parseAllUrls`（:207-214）`log.error`→`log.warn`（消息不变，保留 url/scanRunId/error，scanRunId 可关联 DB scanRun 记录）；底层 `downloadAndParse`（:324-331）重复 WARN 删除，包装为 IOException 的逻辑与注释不变，失败统一由上层记录；
- **StaticAlarmReceiveServiceImpl（#13，链路 E）**：`buildScanRunEntity`（:159-166）`log.error`→`log.warn`（消息与上下文参数完全不变）；返回 `Optional.empty()` 与上层 :95 WARN（含 dto 全量）保留；拒绝入库与响应行为完全不变。

### 6.6 其他组件

| 组件                         | 序号    | 设计                                                                                                                                                                                                                        |
| ---------------------------- | ------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| CheckboardRepoAccessHelper   | #10     | 5 处同款「查询为空→返回 null→上层 fail-closed」预期分支 `error`→`warn`：resolveIncRepo（补 uuid 参数，LogSanitizer.sanitize）、repo details（降级）、resolveFullRepoBySummaryId（补 summaryId）等；fail-closed 返回语义不变 |
| SecurityHelper               | #24     | encrypt/decrypt 空入参分支（:48/:63）`error`→`warn`；返回 null 行为不变                                                                                                                                                     |
| SuppressionScanServiceImpl   | #22     | 级别保留 ERROR；上下文增强：`sendGet` 失败消息补 platform + 异常原因（**待实施**）                                                                                                                                          |
| ProblemshieldDelegateImpl    | #34     | :2470 `log.error`→`log.warn`，返回值与分支不变（**待实施**）                                                                                                                                                                |
| GitCodeHelper                | #35     | 级别保留（外部超时真故障）；文案修复：占位符替代字符串拼接（**待实施**）                                                                                                                                                    |
| GitCodePlate                 | #30     | :79-85 对 prDetail 的 base/head/user 判空：null → `warn("unexpected pr detail structure, missingField={}")` 并跳过对应字段赋值；:88 消息 gitee→gitcode 修正（**待实施，行为修正需复核**）                                   |
| XxlJobRemotingUtil           | #21     | 代码不动（框架内部日志）；运维排查项：Nacos `xxl.job.admin.addresses`、admin 实例健康、网络策略                                                                                                                             |
| ExcelReportImpl / Mongo 查询 | #27/#37 | 不修改，保留 ERROR（应触发告警的真异常）                                                                                                                                                                                    |

### 6.7 DDL：pre_commit_record.log 列加宽（#8，链路 C 根因）

- **根因（生产堆栈人工确认）**：`pre_commit_record.log` 为 `TEXT`（65535 字节，utf8mb4 下中文 3 字节/字符 ≈2.1 万汉字），auto-fix 脚本全量输出（PipelineDelegateImpl:127-142 无截断）写入超限触发 `MysqlDataTruncation` → DataIntegrityViolation；catch 换短消息二次 insert 成功，故每事件仅 1 条 ERROR 但脚本输出丢失；
- **修复**：仅 DDL——liquibase changeSet `modify-pre-commit-record-log-to-mediumtext`（db.changelog.xml:66-77）：`modifyDataType` log 列 `TEXT`→`MEDIUMTEXT`（16MB），`preConditions` tableExists onFail=MARK_RAN；代码零改动；
- **前向迁移既有数据无损**（仅扩大容量）；**rollback 为列宽收缩，存在前置约束**：回滚 MEDIUMTEXT→TEXT 时若表中已存在 >65,535 字节的行（本需求消除的常态场景，30 天 1,462 次），MySQL strict 模式下 ALTER 报 1406 Data too long 导致回滚中断（DATABASECHANGELOG 与表结构不一致），非 strict 模式下静默截断（复现「脚本输出丢失」故障）——**回滚前必须确认无 `OCTET_LENGTH(log) > 65535` 的行，或选择不回退列宽（保留 MEDIUMTEXT）**；该 rollback 策略随 codecheck 实现 PR 最终定案并在实现侧落实；
- 原「唯一键冲突、先查后写」假设作废（24h 版结论修订，已在清单留痕）。

## 7. 行为修正与重点复核项

> 改逻辑标注共 5 处（#29 记账部分 / #30 / #32 / #33 / #36）；#8 为 DDL 容量变更（明细口径「否」），因涉及表结构变更一并列入本节重点复核。

| 序号        | 位置                         | 修正内容                                                                                           | 复核要点                                                                                                            |
| ----------- | ---------------------------- | -------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| #8          | db.changelog.xml             | log 列 TEXT→MEDIUMTEXT（仅扩大存储容量）                                                           | 前向迁移存量数据无损（仅扩容量）；rollback 为列宽收缩需前置校验（见 §6.7）；liquibase preConditions/rollback 正确性 |
| #29         | RuleSetScheduleTask:831→:798 | 超时 catch 后当前按「成功」写入已处理集合，该仓规则集将永不重试同步——超时应按失败计数、不 addToSet | **待实施+待复核**（日志级别不变）；确认重试语义预期                                                                 |
| #30         | GitCodePlate:79-88           | base/head/user 判空后跳过缺失字段（原 NPE 中断后续赋值，改后解析结果更完整）                       | 确认字段缺失时的预期行为（跳过 vs 中断）                                                                            |
| #32/#33/#36 | GlobalExceptionHandler 兜底  | 保留 ERROR；按堆栈排查 export 链路 wrapper 构造 / NPE 点 / SQL 构造缺陷并修复                      | 修复后该类日志自然消失；缺陷修复单独确认（不在日志治理 PR 内强行修复）                                              |

## 8. 保留 ERROR 清单（修复后剩余 ≈1,095 条/30 天，均为真系统级异常）

| 构成                         | 序号       | 30 天量 | 说明                                                 |
| ---------------------------- | ---------- | ------- | ---------------------------------------------------- |
| RestCodeCheckUtil 网络异常族 | #9/#26/#28 | 1,050   | DNS 解析失败为主（1,038）；运维修复 DNS/网络后可再降 |
| XxlJob admin 连通            | #21        | 19      | 框架内部日志；运维排查 Nacos 配置与实例健康          |
| SuppressionScanServiceImpl   | #22        | 16      | 外部依赖故障；补 platform/cause 上下文               |
| MongoDB 真故障               | #27/#37    | 6       | 应触发告警                                           |
| RuleSet 同步超时             | #29        | 3       | 外部慢；级别保留                                     |
| GitCode PR 详情超时          | #35        | 1       | 低频                                                 |

上表合计 1,095 条，均为真系统级异常（与标题口径一致）。**另有待排查 Bug 告警 5 条（#32/#33/#36，定性「代码 Bug」，当前仍以 ERROR 打印）不在本表合计口径内**——修复缺陷后自然消失，见 §7。

## 9. requirement-design-check 核对结论

| 检查项            | 结论                                                                                                                     |
| ----------------- | ------------------------------------------------------------------------------------------------------------------------ |
| 跨仓影响面        | 仅 openlibing-codecheck；gateway/framework/common、Nacos、RDS DDL（单列加宽）、DDS、RabbitMQ、xxl-job 均无契约/拓扑变化  |
| 表结构与索引      | `pre_commit_record.log` TEXT→MEDIUMTEXT：仅容量变化，无索引变更；liquibase changeSet 带 preConditions + rollback         |
| 接口精简/契约     | 无接口增删改；响应码、响应结构、BusinessException code/message 全部不变                                                  |
| 接口授权/敏感数据 | 无新增接口；日志增强均经 `LogSanitizer.sanitize` / `sanitizeAndMask` 处理（uuid/summaryId/url/请求体），不新增明文敏感面 |
| 幂等与防重        | 不涉幂等写路径；任务状态回滚/重试语义不变（#29 记账修正待复核后另行实施）                                                |
| 中间件语义        | RabbitListener 确认/重试、xxl-job 调度、Mongo 读写行为不变                                                               |
| 日志治理专项      | 降级仅限「预期分支/用户输入/数据态」；401/403/5xx/未知异常一律保留 ERROR，防止掩盖真实故障                               |

## 10. 验收标准与效果度量

1. **指标效果**：发布后观察 ≥3 天，「服务日志报错详情(24小时)」error 条数回落至 ≈36 条/日量级（允许突发故障日抬升，但不再有 Top2 类业务态噪音）；#1/#2 两类消息在 error 流中清零（转入 warn 流）；
2. **行为等价**：PR auto-fix、全量/增量任务同步、规则集同步、SARIF 解析、静态告警接收、消费者重试链路回归通过——对外响应码/结构与任务状态机与改动前一致；
3. **可回溯**：37 项逐条在清单「修改点记录」列可定位（文件：行 + 分支 + 验证方式）；人工复核结果列逐条标记；
4. **质量门禁**：mvn compile / 单测 / pre-commit（gitleaks、prettier、eslint——按仓库实际钩子）/ 增量覆盖按仓库要求执行。

## 11. 风险与应对

| 风险                            | 影响             | 应对                                                                                                          |
| ------------------------------- | ---------------- | ------------------------------------------------------------------------------------------------------------- |
| 401/403 误降级掩盖凭证失效      | 鉴权故障发现延迟 | 分级白名单显式排除 401/403（保留 ERROR）；#1 治本项（token 失效兜底链）单独跟进                               |
| WARN 量膨胀（噪音转移而非消除） | warn 日志量上涨  | 发布后监控 WARN 总量变化；WARN 均带归因上下文（状态码/uuid/repoType），可按消息聚合观察                       |
| 定性误判（把系统异常降级）      | 指标漏报         | 37 项逐条人工复核留痕；保留项白名单（§8）明确；NPE/SQL/Mongo/网络族全部保留 ERROR                             |
| DDL 变更风险                    | 表结构变更       | 仅单列容量加宽（TEXT→MEDIUMTEXT），前向迁移既有数据无损（仅扩容量）；rollback 为列宽收缩需前置校验（见 §6.7） |
| 复核进行中项（#17-#37）结论变化 | 方案返工         | 开发按当前策略先行、以复核结论为准；行为修正项（#29/#30）单独复核后才实施                                     |
| 链路 E 双 WARN 残留             | 少量重复         | 111 条/30 天，重复量小；如需彻底去重按复核结论二选一                                                          |

## 12. 实施状态（分支 fix-error-log-warn，工作区改动 13 文件 +259/-80，未提交）

| 状态             | 覆盖项                                                                                                                                                         | 说明                                                                  |
| ---------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| 已实施（待提交） | #1-#10、#11、#13、#14、#16、#17、#24、#26、#28（网络族保留 ERROR + host 补充 + 7 处调用方去重，随 #9 同一改动实施）及由 #7 统一覆盖的 #12/15/18/19/20/23/25/31 | 修改点逐条见清单「修改点记录」列（含文件：行与 mvn compile 验证记录） |
| 待实施           | #22（SuppressionScan 上下文增强）、#30（GitCodePlate 判空）、#34（Problemshield 降级）、#35（GitCodeHelper 文案）                                              | 策略已定，随复核进度实施                                              |
| 待复核后实施     | #29（超时记账修正）                                                                                                                                            | 行为修正，日志级别不变                                                |
| 待排查修复       | #32/#33/#36（MybatisPlus / NPE / SQLSyntaxError）                                                                                                              | 保留 ERROR，按堆栈排查，修复后自然消失                                |
| 运维排查         | #9 网络族（DNS）、#21 xxl-job admin 连通                                                                                                                       | 修复后剩余量可在 ≈36.5 条/日基础上再降                                |
| 独立跟进         | #1 治本项（getAutoFormatRepoAccessToken 失效 token 兜底链排查）                                                                                                | 不在本次日志治理范围                                                  |

## 13. 关键设计决策与取舍记录

| #   | 决策                                            | 备选方案（放弃原因）                                                                                                         | 依据/裁决                                                          |
| --- | ----------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------ |
| D1  | 用户入参/数据态异常降 `WARN`，而非删除日志      | 删除（丢失排查线索）；DEBUG（默认日志级别通常不输出，排查时不可见）                                                          | 需求理念 3；保留归因上下文且不入 error 指标                        |
| D2  | 401/403 凭证类与 5xx 保留 ERROR                 | 一律按 4xx 降级（凭证失效、服务故障会被噪音淹没，漏报系统故障）                                                              | §6.1 分级白名单显式排除；防止掩盖真实故障                          |
| D3  | #8 选 DDL 列加宽（TEXT→MEDIUMTEXT）而非代码截断 | 代码侧截断脚本输出（丢失去痕证据，auto-fix 修复回溯依赖全量输出；且需改动写入链路，违背「仅日志治理」边界）                  | 生产堆栈人工确认根因；DDL 为最小变更                               |
| D4  | rollback 列宽收缩设前置约束                     | 无条件回退（strict 模式遇超长行 1406 中断、非 strict 静默截断，见 §6.7）；保持 MEDIUMTEXT 不回退（列为备选，随实现 PR 定案） | 检视意见（P2）修订；回滚前校验 OCTET_LENGTH                        |
| D5  | 原始 APM 导出不脱敏随 spec 归档                 | 脱敏消息列（破坏「原始导出」证据性质，人工复核需对照原文）；从归档移除（复核与审计失去对账依据）                             | docs 为内部私有仓 + clean-redundant-log 先例；数据敏感性说明见 §14 |
| D6  | #29 超时记账修正与日志治理分离                  | 随本 PR 一并修（属行为修正，违背硬约束「修复不改业务逻辑」）                                                                 | 需求硬约束；单独复核后实施（§7）                                   |
| D7  | 真 system 级异常保留 ERROR 白名单（§8）         | 全部降级（指标清零但漏报真实故障）                                                                                           | 需求理念 1；宁可保留告警不漏报                                     |

## 14. 评审材料

- 需求提案与验收标准：[proposal.md](./proposal.md)；实现任务拆解与进度：[tasks.md](./tasks.md)
- 设计评审页：[design-review.html](./design-review.html)（与本文 v1 同步，2026-12-15；冲突时以本文为准）
- 策略与复核唯一权威：[error日志清理策略清单_2026-12-14.xlsx](./error日志清理策略清单_2026-12-14.xlsx)（总览 / Error明细与修复建议 / 问题链路分析 三 sheet）
- 原始数据：[APM_异常_2026-12-14_1797212290189.csv](./APM_异常_2026-12-14_1797212290189.csv)（**内部原始导出，未脱敏**：消息列含内部服务域名、OBS 路径、userId/repo/任务标识等生产运行信息，仅限内部私有仓归档与人工复核对照，不对外分发；与 §6/§9 中「日志增强经 LogSanitizer 处理、不新增明文敏感面」的声明分属两个层面——后者指业务代码新增的日志改动，前者指需求方提供的存量证据材料）
- 需求原文：[user-request-desc.md](./user-request-desc.md)
