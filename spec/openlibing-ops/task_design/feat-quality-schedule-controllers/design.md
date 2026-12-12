# feat-quality-schedule-controllers — 技术设计

## 方案概述

定时触发从应用内 `@Scheduled` 外移到 DolphinScheduler：同步编排逻辑收敛到
`QualityAssessmentSyncService.syncAllReports()`，由 `POST /schedule/quality-assessment/sync`
触发；质量管理定时任务 controller 集中到 `api/controller/qualityschedule/` 包。

## 关键决策

| 决策               | 内容                                                                                     | 原因                                                                              |
| ------------------ | ---------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------- |
| 触发方式           | DolphinScheduler HTTP 调用 `POST /schedule/quality-assessment/sync`                      | 需求第 1 条，编排收敛到调度平台                                                   |
| 灰度防护           | 接口内程序化检查 `APP_VERSION`（空白或 stable 视为稳定版），灰度实例返回提示并跳过       | 保留原 `ConditionalOnStableVersion` 防重复同步语义（HTTP 触发下改由业务代码保证） |
| 编排归属           | 逻辑迁至 `app/service/qualityassessment/QualityAssessmentSyncService`，controller 保持薄 | 遵循既有分层，便于复用与测试                                                      |
| 返回结构           | `Result<String>` 汇总描述（成功 N 个，失败 M 个）                                        | 便于 DolphinScheduler 日志与人工核对                                              |
| basic-metrics 迁移 | 仅移动 Java 包路径，URL 不变                                                             | 前端与既有调用方零改动                                                            |
| 扩展点             | 保留 `QualityAssessmentSyncTask` 扩展点聚合                                              | 新模块接入方式不变                                                                |

## 涉及文件

| 文件                                                                  | 操作                                     | 说明                                                                              |
| --------------------------------------------------------------------- | ---------------------------------------- | --------------------------------------------------------------------------------- |
| `infrastructure/job/qualityassessment/QualityAssessmentSyncJob.java`  | 删除                                     | @Scheduled 定时任务移除                                                           |
| `api/controller/qualityschedule/QualityAssessmentTaskController.java` | 新增                                     | `POST /schedule/quality-assessment/sync`（质量评估定时任务）                      |
| `api/controller/qualityschedule/QualityPlanningTaskController.java`   | 新增（自 productquality 包迁入并重命名） | `POST /projects/product-quality/basic-metrics/sync`（质量策划定时任务，URL 不变） |
| `app/service/qualityassessment/QualityAssessmentSyncService.java`     | 新增                                     | 同步编排（原 Job 逻辑）+ 灰度跳过                                                 |
| `src/test/java/.../QualityAssessmentSyncServiceTest.java`             | 新增                                     | 灰度跳过/成功/失败统计单测                                                        |

## 风险 & 缓解

- DolphinScheduler 调用失败或遗漏编排 → 同步不再自动执行，需在调度平台配置定时与告警。
- 灰度与稳定实例同时被 LB 命中 → 灰度实例业务代码直接跳过，不会重复同步。

## 跨仓影响

无。
