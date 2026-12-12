# feat-planning-sync-log — 技术设计

## 方案概述

完全复用 `qa_sync_log` / `QaSyncLogDomainService` 的成熟模式：日志表 `pq_sync_log` 一次同步一条记录，
开始状态"同步中"独立事务先行提交；完成状态跟随业务事务提交；失败状态独立事务回填，
避免业务回滚导致日志长期停留在"同步中"。

## 关键决策

| 决策     | 内容                                                                                   | 原因                                               |
| -------- | -------------------------------------------------------------------------------------- | -------------------------------------------------- |
| 表结构   | 参照 `qa_sync_log`，`report_id` 替换为 `sync_range`（yyyy-MM-dd ~ yyyy-MM-dd）         | 质量策划同步按日期范围执行，无报告维度             |
| DDL 归属 | 并入 `V20261203__quality_basic.sql`，不新建迁移文件                                    | 需求补充要求，避免迁移文件碎片化                   |
| 领域服务 | `PqSyncLogDomainService` 与 `QaSyncLogDomainService` 同构（start/finish/finishFailed） | 复用已验证的事务语义                               |
| 日志标识 | itemCode=BASIC_METRIC，moduleName=质量策划基础指标，syncBy=SYSTEM                      | 与 qa 模块 SYSTEM 身份约定一致                     |
| 接入位置 | `sync()` 在校验 basic 定义之后写开始日志，feign 取数与落库整体包裹 try/catch           | basic 定义缺失属于配置错误，直接拒绝不产生执行记录 |

## 涉及文件

| 文件                                                                   | 操作 | 说明                             |
| ---------------------------------------------------------------------- | ---- | -------------------------------- |
| `resources/sql/V20261203__quality_basic.sql`                           | 修改 | 追加 pq_sync_log 建表语句        |
| `domain/model/productquality/PqSyncLog.java`                           | 新增 | 日志实体                         |
| `domain/mapper/productquality/PqSyncLogMapper.java` + XML              | 新增 | 显式 MyBatis insert/updateFinish |
| `domain/service/productquality/PqSyncLogDomainService.java`            | 新增 | start/finish/finishFailed        |
| `app/service/productquality/ProductQualityBasicMetricSyncService.java` | 修改 | sync() 接入日志                  |
| `src/test/java/.../ProductQualityBasicMetricSyncLogTest.java`          | 新增 | 成功/失败/未配置 3 个用例        |

## 风险 & 缓解

- 失败回填与业务事务并发写同一行 → 回填字段互不重叠（end_time/duration/status），REQUIRES_NEW
  模式与 qa 模块线上验证一致。

## 跨仓影响

无。
