# feat-quality-schedule-controllers（质量管理定时任务改造为 DolphinScheduler 调用）

## 需求背景

`QualityAssessmentSyncJob` 以 `@Scheduled` 每日 02:00 触发质量评估同步，后续将统一迁移到
DolphinScheduler 以 HTTP 形式编排调用定时接口；同时质量管理相关的定时任务 controller 需要集中到
独立包统一管理。

## 功能描述

- 移除 `infrastructure/job/qualityassessment/QualityAssessmentSyncJob` 定时任务类。
- 新建包 `api/controller/qualityschedule/` 存放质量管理定时任务 controller。
- 原 `syncQualityAssessment()` 编排逻辑迁移至 `app/service/qualityassessment/QualityAssessmentSyncService`，
  暴露 `POST /schedule/quality-assessment/sync`（返回成功/失败汇总）；灰度实例（APP_VERSION 非 stable）跳过。
- 基础指标同步控制器迁移至新包并重命名为 `QualityPlanningTaskController`（质量策划定时任务），
  评估同步控制器命名为 `QualityAssessmentTaskController`（质量评估定时任务），
  URL 均保持不变。

## 验收标准

- [ ] 定时任务类删除，DolphinScheduler 可通过 HTTP 接口触发同步
- [ ] 灰度实例调用新接口不执行同步（保留原防重复语义）
- [ ] basic-metrics sync 接口路径与行为不变
- [ ] 相关模块 .md 文档同步更新
- [ ] 单测覆盖编排服务（灰度跳过/成功/失败统计），构建与门禁通过

## 影响范围

- 业务仓 `openlibing-ops`：删除 1 个 Job 类，新增 1 个包（2 个 controller）、1 个编排 Service、1 个单测。
- 文档仓 `openlibing-docs`：4 个质量评估 api 文档 + 2 处 spec 设计文档同步更新。
