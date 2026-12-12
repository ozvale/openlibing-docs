# feat-metric-custom-flag：design

## 1. 方案概述

字段语义沿用 `pq_metric_plan.custom_flag`：

- 列定义统一：`custom_flag TINYINT NOT NULL DEFAULT 1 COMMENT '是否自定义：0-否（同步或初始化维护），1-是（默认值）'`，实体字段统一为 `customFlag`（Integer）。
- DB 默认值 1 兜底人工新增；同步/初始化代码路径显式写 0；更新时服务端从原记录继承（`newData.setCustomFlag(oldData.getCustomFlag())`），前端不透传该字段。
- 同步/初始化写 0 的代码路径：

  | 路径                                           | 覆盖表                                                                      | 写入值 |
  | ---------------------------------------------- | --------------------------------------------------------------------------- | ------ |
  | `QaMetricDomainService`/`QaMetricService` 同步 | `qa_metric`                                                                 | 0      |
  | `QaQualityObjectiveDomainService` 同步         | `qa_quality_objective`                                                      | 0      |
  | `QaAssessmentItemInitService` 初始化           | `qa_test_execution_metric`、`qa_residual_issue_metric`、5 张 DFX/资料评估表 | 0      |

- `qa_assessment_summary` 不引入 `custom_flag`（评估结论汇总表无自定义行场景，该表不加此列）。

- 人工新增写 1：策划侧（MetricPlan/FeaturePlan/Objective App Service 的 add）与评估侧（DFX×4、Documentation、KeyRequirement、OutstandingIssue、TestExecution App Service 的 add）显式 `setCustomFlag(1)`，DB 默认值兜底。

## 2. 涉及文件（按包分组概述）

约 60 个文件，按包分组概述如下，不逐文件列举：

| 分组                                        | 变更内容                                                                                                                                                                                                                                  |
| ------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| SQL                                         | `V20261203__quality_basic.sql` 追加 12 条 `ALTER TABLE ... ADD COLUMN custom_flag`（`qa_assessment_summary` 汇总表不涉及）                                                                                                                |
| `domain.productquality` 实体                | `PqQualityObjective`、`PqFeaturePlan` 增加 `customFlag`（Integer）                                                                                                                                                                        |
| `domain.productquality` mapper              | 上述 3 张表 Mapper XML 的 resultMap / insert / update 补充 `custom_flag` 列映射                                                                                                                                                           |
| `app.service.productquality`                | MetricPlan/FeaturePlan/Objective App Service：add 写 1、update 保留原值                                                                                                                                                                   |
| `domain.qualityassessment` 实体             | 10 张评估表实体（`QaMetric`、`QaQualityObjective`、`QaTestExecutionMetric`、`QaOutstandingIssueMetric`、`QaKeyRequirementAssessment`、5 张 DFX/资料评估表）增加 `customFlag`                                                              |
| `domain.qualityassessment` mapper / service | 对应 Mapper XML 列映射；同步（`QaMetricDomainService`、`QaQualityObjectiveDomainService`）、初始化（`QaAssessmentItemInitService`）、卷积（`QaConclusionConvolutionService`）、summary 自动创建（`QaAssessmentSummaryDomainService`）写 0 |
| `app.service.qualityassessment`             | DFX×4、Documentation、KeyRequirement、OutstandingIssue、TestExecution App Service：add 写 1、update 保留原值                                                                                                                              |
| test                                        | 上述路径对应单测（同步写 0、人工新增写 1、更新保留原值）                                                                                                                                                                                  |

详细文件清单以代码变更为准。

## 3. 跨仓影响

- 无外部接口契约变化：`SaveReq` 不接收 `customFlag`，除既有 `MetricPlanResp` 外其余 `Resp` 暂未透出 `customFlag`；前端无需适配。
- 无跨仓依赖变化：不涉及其他仓改动，仅 openlibing-ops 单仓变更。

## 4. 兼容性与回滚

- 列带 `DEFAULT 1`，存量数据自动回填为 1，语义等同于"非同步维护的既有数据"，与同步/初始化写 0 的新数据自然区分，无需数据订正脚本。
- 回滚只需移除代码中 `setCustomFlag` 调用并删除列；列删除不影响既有读写逻辑，属增量列变更。
