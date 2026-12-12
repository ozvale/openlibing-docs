# feat-metric-custom-flag：指标/评估项业务表 custom_flag 语义扩展

> 关联需求：参照 `pq_metric_plan.custom_flag`，将自定义标识扩展到其余指标/评估项业务表。

## 1. 需求背景

- 质量策划模块 `pq_metric_plan` 已有 `custom_flag` 列（是否自定义：0-否（同步或初始化维护），1-是（默认值）），用于区分"同步/初始化产出的数据"与"人工新增的数据"（见 feat-metric-plan-init-sync）。
- 其余指标/评估项业务表缺少同样的标识，无法统一区分数据来源，也不便于后续按来源做统计、筛选与同步保护（如避免人工数据被同步覆盖）。
- 本需求参照 `pq_metric_plan.custom_flag`，将该标识扩展到其余 13 张指标/评估项业务表，统一列定义、实体字段与维护规则。

## 2. 功能描述

- 13 张业务表统一增加 `custom_flag TINYINT NOT NULL DEFAULT 1` 列，注释为"是否自定义：0-否（同步或初始化维护），1-是（默认值）"；实体字段统一为 `customFlag`（Integer）。
- SQL 以 `ALTER TABLE` 形式追加到 `V20261203__quality_basic.sql`（13 条），存量数据按 DEFAULT 回填为 1。
- 字段写入与维护规则：

  | 场景                 | 写入值   | 说明                                                                                                                                  |
  | -------------------- | -------- | ------------------------------------------------------------------------------------------------------------------------------------- |
  | 同步或初始化产出的行 | 0        | `qa_metric`/`qa_quality_objective` 同步、`QaAssessmentItemInitService` 初始化、`QaConclusionConvolutionService` 卷积产出的 summary 等 |
  | 人工新增             | 1        | 服务端显式写 1，DB 默认值兜底                                                                                                         |
  | 更新                 | 保留原值 | 前端不传该字段，服务端从原记录继承                                                                                                    |

- 该字段由服务端维护：`SaveReq` 不接收，除既有 `MetricPlanResp` 外其余 `Resp` 暂未透出，前端无需传参与展示。
- `pq_basic_metric` 为基础指标定义源（整表由同步维护、无人工新增），**不增加**该字段。

### 涉及表清单（13 张）

- 策划侧（2 张）：`pq_quality_objective`、`pq_feature_plan`（既有 `pq_metric_plan` 不变）。
- 评估侧（10 张）：`qa_metric`、`qa_quality_objective`、`qa_test_execution_metric`、`qa_residual_issue_metric`、`qa_key_requirement_assessment`、`qa_dfx_compatibility_assessment`、`qa_dfx_network_security_assessment`、`qa_dfx_performance_assessment`、`qa_dfx_reliability_assessment`、`qa_documentation_assessment`（`qa_assessment_summary` 汇总表无自定义行场景，不引入该字段）。

## 3. 验收标准

- [ ] `V20261203__quality_basic.sql` 追加 13 条 `ALTER TABLE ... ADD COLUMN custom_flag TINYINT NOT NULL DEFAULT 1 COMMENT '是否自定义：0-否（同步或初始化维护），1-是（默认值）'`，存量数据回填为 1。
- [ ] 13 张表对应实体增加 `customFlag`（Integer）字段，注释与列语义一致。
- [ ] 同步/初始化路径写入 0：`QaMetricDomainService`/`QaMetricService`（qa_metric 同步）、`QaQualityObjectiveDomainService`（qa_quality_objective 同步）、`QaAssessmentItemInitService`（初始化）、`QaConclusionConvolutionService`（卷积产出的 summary）。
- [ ] 人工新增路径写 1：策划侧（MetricPlan/FeaturePlan/Objective App Service 的 add）与评估侧（DFX×4、Documentation、KeyRequirement、OutstandingIssue、TestExecution App Service 的 add）均显式 `setCustomFlag(1)`。
- [ ] 更新路径保留原值：update 时 `newData.setCustomFlag(oldData.getCustomFlag())`，前端不透传该字段。
- [ ] `SaveReq` 不新增 `customFlag`；除既有 `MetricPlanResp` 外，`Resp` 不透出该字段。
- [ ] 单元测试覆盖：同步/初始化写 0、人工新增写 1、更新保留原值三类路径。
- [ ] 文档同步更新：两个包各模块 api 文档、两个 design.md、`feat-planning-sync-log/sync-task-api.md`。

## 4. 影响范围

- 表：13 张（2 张策划侧 + 11 张评估侧）。
- 代码包：`com.openlibing.ops.app.service.productquality`、`com.openlibing.ops.domain.productquality`、`com.openlibing.ops.app.service.qualityassessment`、`com.openlibing.ops.domain.qualityassessment`（entity / mapper XML / app service / domain service / test，约 60 个文件）。
- SQL：`V20261203__quality_basic.sql` 追加 13 条 `ALTER TABLE`。
- 接口契约：无外部接口变化（`Resp` 暂未透出 `customFlag`）。
- 文档：本目录 spec 简版 + 既有模块 API 文档更新。
