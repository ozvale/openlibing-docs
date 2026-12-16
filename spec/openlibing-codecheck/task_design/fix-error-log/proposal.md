# codeCheck 服务 ERROR 日志清理

## 需求背景

codeCheck 服务即将对接指标看板，看板有指标「服务日志报错详情(24小时)」，记录服务 24 小时内的 error 级告警。现状 error 级日志太多导致指标严重失真，无法正确反映系统运行状态：APM 平台 30 天（2026-11-14 ~ 2026-12-14）导出共 **196,520 条 ERROR、37 类聚合**，其中仅约 0.6%（1,095 条）为真系统级异常，Top2（getLoginEmail 兜底路径 81,298 条 + CodeArts API 业务响应 59,287 条）合计占 71.6%——大量「已有兜底的用户输入/数据态异常」「外部 API 4xx 业务响应」「链路重复打印」被按 ERROR 记录。

处理理念（需求原文裁决原则）：

1. 确实为系统级异常，该报错报错（保留 ERROR）；
2. 代码 bug 导致的异常，该修复修复（修复后日志自然消失）；
3. 用户入参类异常，该降级降级（error → warn）；
4. error 重复打印需处理（按链路分层分级去重）。

**目标**：让 error 反映真正的系统级异常，确保指标不失真。修复后 ERROR 预计从 ≈6,551 条/日降至 ≈36.5 条/日（降噪 99.4%）。

按需求约定分两阶段实施：**阶段一（分析-记录）**——对 30 天 ERROR 数据逐类分析定性、生成《error日志清理策略清单》（37 类修复建议 + 人工复核列），已由需求方逐条复核（#1-#16 采纳，#17-#37 复核中）；**阶段二（修改-记录）**——按复核结论逐条修复，每修复一条在清单「修改点记录」列留痕（文件：行 + 分支 + 验证方式），确保可定位、可回溯（注：#17-#37 中低风险日志治理项已按现行策略先行实施，属流程偏差待追认，复核结论如有调整随 tasks.md T24 收口同步修正）。

**硬约束**：修复代码不能改变原业务逻辑——对外接口响应码/响应结构、任务状态机（回滚/重试）、消息消费确认语义全部不变；涉及行为修正的条目单独标注并经人工复核后才实施。

## 功能描述

### 1. 文本条件降级（error → warn，8 类 106,540 条）

用户输入/数据态/预期分支的 ERROR 降级为 WARN 并补齐归因上下文，业务分支与返回值完全不变：getLoginEmailByToken 非 2xx 兜底（#1，81,298 条）、任务规则集数据关联缺失（#3，24,304 条）、看板查询无效 uuid（#10，608 条，补 uuid/summaryId 参数）、SARIF 解析失败（#11，155 条，与底层 WARN 合并为一条）、静态告警 repoUrl 解析失败（#13，111 条）、NPE 兜底分支（#17，47 条）、加解密空入参（#24，15 条）、盾同步失败（#34，2 条）。

### 2. CodeArts API 响应按状态码分级（#2/5/6，67,734 条；另 #9/26/28 网络族 1,050 条保留 ERROR）

`RestCodeCheckUtil` 新增统一分级入口：HTTP 4xx（除 401/403 鉴权类保留 ERROR）记 WARN，401/403/5xx/未知保留 ERROR，消息统一携带 HTTP Status；创建任务链路三层重复打印收敛（任务同步第 3 层降 WARN 作汇总定位行）；网络异常族（UnknownHost/SocketTimeout/ConnectTimeout，1,050 条）保留 ERROR 并补充请求 host 上下文、同链路调用方去重。

### 3. 全局异常处理器客户端异常统一降级（#7/12/15/18-20/23/25/31，2,255 条）

新增专用 `@ExceptionHandler` 覆盖 10 类客户端异常（入参缺失/类型不匹配/请求体不可读/HTTP 方法与媒体类型不支持/资源不存在/Jackson 解析族）→ WARN 且不打全栈；原全局兜底逻辑抽为等价私有方法，所有异常的响应码与响应结构与改动前完全一致。

### 4. 异常包装解包分级（#4/14/16，17,426 条）

`RuleSetScheduleTask` submitBatch catch 解包 `ExecutionException` 按真实根因分级（数据配置缺失 → WARN，未知异常保留 ERROR 并打印解包后堆栈）；`CodeCheckEventConsumer` [ALERT] 兜底 catch 沿 cause 链识别 BusinessException(4xx) → WARN，其余保留告警语义；PR auto-fix 入参校验失败（IllegalArgumentException，webhook 外部输入白名单校验）→ WARN（#14，104 条）。

### 5. 修复代码缺陷（#8/30/32/33/36，1,470 条）

- **#8 pre_commit_record.log 列容量（1,462 条，链路 C 根因）**：生产堆栈人工确认 auto-fix 脚本全量输出超出 TEXT(65535 字节) 上限触发 MysqlDataTruncation；修复为 liquibase changeSet 将 log 列加宽为 MEDIUMTEXT(16MB)（preConditions MARK_RAN），代码零改动、前向迁移既有数据无损（仅扩容量）；rollback 为列宽收缩需前置校验（见 design.md §6.7）；
- **#30 GitCodePlate 判空**（待实施）：prDetail 的 base/head/user 判空跳过缺失字段（行为修正，复核后实施）；
- **#32/#33/#36**（MybatisPlusException/NPE/SQLSyntaxErrorException，待排查）：保留 ERROR，按堆栈排查修复后自然消失。

### 6. 保留 ERROR（真系统级异常，9 类 1,095 条）

网络/DNS 异常族、xxl-job admin 连通、MongoDB 真故障、GitCode 超时等保留 ERROR 不动（部分补上下文/去重）；配套运维排查项：DNS/网络、Nacos `xxl.job.admin.addresses` 与 admin 实例健康。

## 非目标

- #1 治本项（`getAutoFormatRepoAccessToken` 兜底链持续返回失效 token 的根因排查）单独跟进，不在本次日志治理范围；
- #29 规则集同步超时记账修正（超时不写入已处理集合）为行为修正，待人工复核后单独实施；
- 指标看板侧改造（消费方）不在本仓范围。

## 验收标准

### 指标效果

- [ ] 发布后观察 ≥3 天，「服务日志报错详情(24小时)」error 条数回落至 ≈36 条/日量级（突发故障日允许抬升）
- [ ] #1/#2 两类消息在 error 流清零（转入 warn 流）
- [ ] WARN 总量变化可解释（噪音转移而非新增，可按消息聚合归因）

### 行为等价（硬约束回归）

- [ ] PR auto-fix 链路：入参校验失败、token 兜底降级行为与返回值不变，记录落库逻辑不变
- [ ] 全量/增量任务同步：任务状态回滚（置 3 失败）与重试语义不变，BusinessException code/message 拼装不变
- [ ] 规则集同步：处理成功/失败记账与重试语义不变（#29 修正实施前）
- [ ] SARIF 解析 / 静态告警接收：拒绝入库与响应行为不变
- [ ] MQ 消费者：消息确认/重试行为不变
- [ ] 全局异常处理器：所有异常类响应码与响应结构与改动前一致（含 4010103 等既有分支）

### 可回溯与复核

- [x] 37 类逐条在策略清单「Error明细与修复建议」sheet 记录：定性、策略、方案、是否改逻辑、预计消除量、人工复核结果
- [ ] 每条修复在「修改点记录」列留痕（日期 + 分支 + 文件：行 + 验证方式），与代码一一对应
- [ ] 每修复一个 error 先经需求方确认后再继续开发（需求原文阶段二第 1 条）
- [ ] 行为修正项（#29/#30）与待排查 Bug（#32/#33/#36）单独复核确认后才实施/关闭

### 质量门禁

- [x] 每个修复点 `mvn compile` 通过
- [ ] 单测/增量覆盖按仓库要求执行
- [ ] pre-commit（gitleaks、prettier 等）全部通过

## 验证证据

- 分支 `fix-error-log-warn`（基于 origin/master aa132743）工作区改动 13 文件 +259/-80；#1-#10、#11、#13、#14、#16、#17、#24 及统一 handler 覆盖的 9 类（#12/15/18/19/20/23/25/31）已实施，逐条 `mvn compile` 验证通过（见清单「修改点记录」列）；#22（SuppressionScanServiceImpl 上下文增强）待实施
- 策略定性依据：`APM_异常_2026-12-14_1797212290189.csv`（30 天原始导出）+ 24h 版清单结论全部沿用
- 详细设计与评审页：[design.md](./design.md) / [design-review.html](./design-review.html)

## 影响范围

- CodeArts API 封装：`RestCodeCheckUtil`
- 全局异常处理：`GlobalExceptionHandler`
- 任务同步：`SaveFullTaskResult`、`SaveIncTaskResult`、`RuleSetScheduleTask`、`ScheduleDelegateImpl`
- PR auto-fix：`PipelineDelegateImpl`
- 消费者与告警：`CodeCheckEventConsumer`、`SarifParseServiceImpl`、`StaticAlarmReceiveServiceImpl`
- 其他组件：`CheckboardRepoAccessHelper`、`SecurityHelper`、`SuppressionScanServiceImpl`、`ProblemshieldDelegateImpl`、`GitCodeHelper`、`GitCodePlate`
- DDL：`db.changelog.xml`（pre_commit_record.log TEXT→MEDIUMTEXT）
- 配置：无新增配置；指标看板（消费方）无改动
