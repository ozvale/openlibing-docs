# feat-planning-sync-log（质量策划同步日志表）

## 需求背景

质量策划基础指标同步已改造为 DolphinScheduler HTTP 触发的定时任务，需要参照 `qa_sync_log`
为其建立同步日志表，记录每次同步的执行情况，便于追踪与排障。

## 功能描述

- 新建 `pq_sync_log` 表（参照 `qa_sync_log` 设计，`report_id` 替换为 `sync_range` 同步数据范围），
  DDL 并入 `V20261203__quality_basic.sql`。
- 新增 `PqSyncLog` 实体、`PqSyncLogMapper`（显式 MyBatis + XML）、`PqSyncLogDomainService`
  （start/finish/finishFailed，与 `QaSyncLogDomainService` 同构，失败回填 REQUIRES_NEW 独立事务）。
- `ProductQualityBasicMetricSyncService.sync()` 接入日志：开始记"同步中"（itemCode=BASIC_METRIC，
  moduleName=质量策划基础指标，syncRange=起止日期，syncBy=SYSTEM），完成回填耗时与完成状态，
  失败独立事务回填失败状态。

## 验收标准

- [ ] 同步成功在 pq_sync_log 落一条完成记录
- [ ] 同步失败（如 feign 调用失败）落失败记录，不随业务事务回滚丢失
- [ ] 未配置 basic 指标定义时不写日志（业务启动前直接拒绝）
- [ ] 构建与门禁通过，模块 .md 文档同步更新

## 影响范围

- 业务仓 `openlibing-ops`：新增 DDL（并入 V20261203）、实体/Mapper/XML/领域服务、同步服务接入、3 个单测。
- 文档仓 `openlibing-docs`：feat-basic-metric-sync design.md 同步更新。
