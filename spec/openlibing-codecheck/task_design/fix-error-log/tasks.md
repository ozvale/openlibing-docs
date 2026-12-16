# codeCheck 服务 ERROR 日志清理 — 实现任务（openlibing-codecheck）

## 进度: 阶段一（分析-记录）已完成；阶段二（修改-记录）进行中——16 项修复单 + 统一 handler 覆盖 9 类已实施（工作区待提交），待实施 4 项 / 待复核 1 项 / 待排查 3 类

> 基线（2026-12-15）：实施分支 openlibing-codecheck `fix-error-log-warn`（基于 origin/master aa132743），工作区改动 13 文件 +259/-80 未提交；逐条修改点回溯记录见 [error日志清理策略清单_2026-12-14.xlsx](./error日志清理策略清单_2026-12-14.xlsx)「Error明细与修复建议」sheet 的「修改点记录」列；设计见 [design.md](./design.md)，评审页 [design-review.html](./design-review.html)，需求原文 [user-request-desc.md](./user-request-desc.md)。
>
> 流程约定（需求原文）：每修复一个 error 先向需求方确认，确认 ok 后继续；每修改一条在清单「修改点记录」列记录修改点（日期 + 分支 + 文件：行 + 验证方式）；修复不得改变原业务逻辑。

## 准备

- [x] T0 分支创建：openlibing-codecheck `fix-error-log-warn`（基于 origin/master aa132743）；docs 仓归档目录 `spec/openlibing-codecheck/task_design/fix-error-log/` 就位（user-request-desc.md + APM 30 天导出 CSV）

## 阶段一：分析-记录（需求原文第一步）

- [x] T1 30 天 ERROR 数据分析：APM 导出 196,520 条 / 37 类聚合，逐类定位代码位置、触发场景与根因（含 8 条重复打印链路 A-H 分析）
- [x] T2 生成策略清单 Excel：《error日志清理策略清单_2026-12-14.xlsx》三 sheet（总览 / Error明细与修复建议 37 项 / 问题链路分析），含定性、修复策略、具体方案、是否改逻辑、预计消除量（合计降噪 99.4%）；与 24h 版（2026-12-11）逐项比对留痕
- [x] T3 人工复核第 1 批：#1-#16 采纳（2026-12-14）；#17-#37 复核中（策略先行、以复核结论为准）

## 阶段二：修改-记录（需求原文第二步，按复核结论逐条实施）

### 已实施（工作区待提交，逐条 mvn compile 验证通过）

- [x] T4 RestCodeCheckUtil 按状态码分级（#2）：新增 `logNonSuccessResponse`（4xx 除 401/403 → WARN；401/403/5xx/未知 → ERROR）接入 signAndExecute / signAndExecuteWithException / getTaskProgress 业务码分支；resultMap 与 BusinessException 语义不变
- [x] T5 创建任务链路三层去重（#5）：RestCodeCheckUtil createCodeCheckTask/runCodeCheckTask 内部 error → warn；ScheduleDelegateImpl createFullTask error → warn（汇总定位行）
- [x] T6 任务结果同步链路分级（#3/#6）：SaveFullTaskResult handleBusinessExceptionAndRollback 按 e.getCode() 分级（4xx→WARN，5xx 保留 ERROR，回滚只调一次）；SaveIncTaskResult 同款分级 + 50002 "repo id is null" 数据态 → WARN（其余失败保留 ERROR）
- [x] T7 RuleSetScheduleTask 解包分级（#4）：submitBatch catch 解包 ExecutionException.getCause()，IAE/ISE（数据配置缺失）→ WARN，其余保留 ERROR 并打印真实根因
- [x] T8 PipelineDelegateImpl PR auto-fix 链路（#1/#14/#17）：getLoginEmailByToken 非 2xx 与 NPE 族 error → warn（补 repoType/httpStatus）；prCodeAutoFix catch 拆分 IllegalArgumentException → WARN；降级返回与记录落库逻辑不变
- [x] T9 GlobalExceptionHandler 客户端异常统一 handler（#7 及 #12/15/18/19/20/23/25/31）：10 类客户端异常 → WARN 不打全栈；原兜底抽为 resolveDataResult + unwrapCause（响应码/结构逐行等价）
- [x] T10 DDL 加宽（#8，链路 C 根因）：liquibase changeSet `modify-pre-commit-record-log-to-mediumtext`，pre_commit_record.log TEXT → MEDIUMTEXT(16MB)，preConditions MARK_RAN；代码零改动；前向迁移存量数据无损（仅扩容量），rollback 为列宽收缩需前置校验（见 design.md §6.7）
- [x] T11 消费者与告警链路（#11/#13/#16）：CodeCheckEventConsumer [ALERT] catch 按根因 4xx → WARN（findRootBusinessException，不引新依赖）；SarifParseServiceImpl 同一失败 URL 双条合并为一条；StaticAlarmReceiveServiceImpl repoUrl 解析失败降 WARN
- [x] T12 其他组件降级与增强（#9/10/24/26/28）：CheckboardRepoAccessHelper 5 处预期分支降 WARN 补 uuid/summaryId；SecurityHelper 空入参降 WARN；RestCodeCheckUtil 网络异常族保留 ERROR 补请求 URL + 同链路去重（等 7 处调用方）
- [x] T13 修改点记录回写：T4-T12 逐条写入清单「修改点记录」列（2026-12-14 修复#1-#10/#11/#13/#14/(16)/(17)/(24) 及序号7 统一覆盖记录，含文件：行与验证方式）

### 待实施（策略已定，随复核进度推进）

- [ ] T14 #34 ProblemshieldDelegateImpl :2470 error → warn（返回值与分支不变）；#22 SuppressionScanServiceImpl 保留 ERROR + 上下文增强（platform/cause）
- [ ] T15 #35 GitCodeHelper 超时保留 ERROR + 文案占位符化（消除 "errortimeout" 拼接缺陷）
- [ ] T16 #30 GitCodePlate prDetail base/head/user 判空跳过缺失字段 + :88 gitee→gitcode 文案修正（行为修正，先复核预期行为再实施）
- [ ] T17 #29 规则集同步超时记账修正：超时按失败计数、不写入已处理集合（行为修正，日志级别不变；**待人工复核后实施**）

### 待排查修复（保留 ERROR，修复后自然消失）

- [ ] T18 #32 MybatisPlusException（export 链路 wrapper 构造排查）
- [ ] T19 #33 GlobalExceptionHandler NPE 点排查（summary/project/repo 接口）
- [ ] T20 #36 SQLSyntaxErrorException SQL 构造点排查

### 配套排查与跟进（不在本分支代码改动范围）

- [ ] T21 运维排查：DNS/网络（#9 UnknownHost 族 1,038 条）、xxl-job admin 连通（#21，Nacos `xxl.job.admin.addresses` + 实例健康）
- [ ] T22 治本跟进：#1 getAutoFormatRepoAccessToken 兜底链持续返回失效 token 的根因排查（单独需求）
- [ ] T23 链路 E 双 WARN 去重决策：StaticAlarmReceiveServiceImpl 上下层二选一（111 条/30 天，按复核结论定）

## 收尾

- [ ] T24 阶段二复核收口：#17-#37 复核结论回填清单「人工复核结果」列；策略如有调整同步 design.md / tasks.md / 清单升版
- [ ] T25 全部修改点补齐单测/增量覆盖（按仓库要求），pre-commit 全过，提交分支并推送 fork 提 PR（关联本 spec）
- [ ] T26 beta 自测与效果验证：发布后观察 ≥3 天「服务日志报错详情(24小时)」指标回落至 ≈36 条/日量级；#1/#2 在 error 流清零；WARN 总量变化可解释；行为等价回归（任务状态机/响应码/消费确认）通过
- [ ] T27 验收留痕：proposal.md 验收标准逐项勾选 + 验证证据补齐；清单「修改点记录」与 PR commit 一一对应复核
