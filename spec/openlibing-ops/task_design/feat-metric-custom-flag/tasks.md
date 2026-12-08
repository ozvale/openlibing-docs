# feat-metric-custom-flag：tasks

## 1. SQL

- [x] `V20261203__quality_basic.sql` 追加 14 条 `ALTER TABLE ... ADD COLUMN custom_flag TINYINT NOT NULL DEFAULT 1 COMMENT '是否自定义：0-否（同步或初始化维护），1-是（默认值）'`（策划侧 3 张 + 评估侧 11 张）。

## 2. 实体（Entity）

- [x] 策划侧：`PqBasicMetric`、`PqQualityObjective`、`PqFeaturePlan` 增加 `customFlag`（Integer）。
- [x] 评估侧：`QaMetric`、`QaQualityObjective`、`QaTestExecutionMetric`、`QaOutstandingIssueMetric`、`QaKeyRequirementAssessment`、`QaAssessmentSummary`、`QaDfxCompatibilityAssessment`、`QaDfxNetworkSecurityAssessment`、`QaDfxPerformanceAssessment`、`QaDfxReliabilityAssessment`、`QaDocumentationAssessment` 增加 `customFlag`（Integer）。

## 3. Mapper XML

- [x] 上述 14 张表对应 Mapper XML 的 resultMap / insert / update 补充 `custom_flag` 列映射。

## 4. Service

- [x] 同步/初始化写 0：`ProductQualityBasicMetricSyncService`、`QaMetricDomainService`/`QaMetricService`、`QaQualityObjectiveDomainService`、`QaAssessmentItemInitService`、`QaConclusionConvolutionService`、`QaAssessmentSummaryDomainService`。
- [x] 人工新增写 1：策划侧 MetricPlan/FeaturePlan/Objective App Service 的 add 方法；评估侧 DFX×4、Documentation、KeyRequirement、OutstandingIssue、TestExecution App Service 的 add 方法。
- [x] 更新保留原值：上述 App Service 的 update 方法 `newData.setCustomFlag(oldData.getCustomFlag())`。
- [x] 前端不透传：`SaveReq` 不新增 `customFlag`；除既有 `MetricPlanResp` 外其余 `Resp` 不透出。

## 5. 单测

- [x] 同步/初始化写 0 路径单测（`ProductQualityBasicMetricSyncServiceTest`、`QaMetricDomainServiceTest`、`QaQualityObjectiveDomainServiceTest`、`QaAssessmentItemInitServiceTest`、`QaConclusionConvolutionServiceTest`、`QaAssessmentSummaryDomainServiceTest` 等）。
- [x] 人工新增写 1 / 更新保留原值路径单测（DFX×4、Documentation、TestExecution、FeaturePlan、Objective、MetricPlan 等对应 ServiceTest）。

## 6. docs

- [x] 策划侧 api 文档：`metric-plan-api.md`、`quality-objective-api.md`、`feature-plan-api.md` 补充 `customFlag` 说明。
- [x] 评估侧 api 文档：`metric-api.md`、`quality-objective-api.md`、`test-execution-api.md`、`outstanding-issue-api.md`、`key-requirement-api.md`、`assessment-summary-api.md`、5 张 DFX/资料评估 api 文档补充 `custom_flag` 说明。
- [x] 两个包 `design.md` 补充 `custom_flag` 增量说明。
- [x] `feat-planning-sync-log/sync-task-api.md` 补充语义扩展说明。
- [x] 本目录 spec 简版（proposal.md / design.md / tasks.md）落盘。
