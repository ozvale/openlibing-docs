# feat-metric-plan-init-sync — 技术设计

## 方案概述

以 pq_basic_metric 为唯一数据源（定时同步任务按项目维护实际值/点灯状态），度量指标策划通过
"惰性初始化 + 手动同步 + 更新重算"三个入口消费它，人工修改通过 manual_target_flag /
manual_actual_flag / custom_flag 三个标志位保护。

## 关键决策

| 决策       | 内容                                                                                                                                                     | 原因                                                                          |
| ---------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------- |
| 修改入口   | 沿用既有 `/metric-plans/update`，不新建 /catalogs/update                                                                                                 | 用户确认：该路径在代码中不存在，避免重复端点                                  |
| 初始化取数 | pq_basic_metric 项目行优先，缺失回退 basic 定义行                                                                                                        | 用户确认：项目行含同步后的实际值/状态，basic 行保证未跑同步的项目也有指标框架 |
| 手动同步   | `POST /metric-plans/sync`（milestoneId，canWrite）                                                                                                       | 用户确认；补缺失行 + 刷新非自定义行                                           |
| 人工保护   | custom_flag=1 整行跳过同步；manual_target_flag=1 不覆盖目标值；manual_actual_flag=1 不覆盖实际值且不重算状态                                             | 需求 4                                                                        |
| 点灯重算   | `ProductQualityBasicMetricSyncService.recalculateStatus(code, actual, target)` 静态方法，复用 compare/thresholdWithYellow/coverRateStatus 等既有规则函数 | 需求 6：与定时任务同一套规则；prDurationP90 阈值取行目标值，解析失败回退 60   |
| 状态语义   | update 时目标值变化不重算状态（仅实际值变化触发），与需求 6 表述一致                                                                                     | 简化语义，人工改目标值后由下次同步/手动刷新校正                               |
| SQL        | 新增 insertBatch、updateSyncFieldsById（动态 set，影响行数≠1 抛异常）；修复 update 重复 milestone_name 冗余                                              | 显式 MyBatis + openlibing_quality 前缀                                        |

## 涉及文件（commit 38c62250，15 文件 +908/-28）

| 文件                                                            | 操作                                                                                                         |
| --------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| `resources/sql/V20261203__quality_basic.sql`                    | pq_metric_plan ALTER（增 7 列删 2 列）                                                                       |
| `domain/model/productquality/PqMetricPlan.java`                 | 字段增删                                                                                                     |
| `api/request/.../MetricPlanSaveReq.java`                        | 删 metricAttribute/itActualValue                                                                             |
| `api/response/.../MetricPlanResp.java`                          | 删 2 列，增 metricCode/lightAlgorithm/unit/4 个标志                                                          |
| `domain/mapper/.../PqMetricPlanMapper.java` + XML               | 列同步 + insertBatch + updateSyncFieldsById                                                                  |
| `domain/service/.../ProductQualityMetricPlanDomainService.java` | initMetricPlansFromBasic / syncMetricPlansFromBasic                                                          |
| `app/service/.../ProductQualityMetricPlanService.java`          | getPage 惰性初始化 / create 置标志 / update 人工标志+重算 / sync                                             |
| `app/service/.../ProductQualityBasicMetricSyncService.java`     | recalculateStatus 公共方法                                                                                   |
| `app/service/.../ProductQualityCatalogService.java`             | init 事务内追加指标初始化                                                                                    |
| `api/controller/.../ProductQualityMetricPlanController.java`    | POST /sync                                                                                                   |
| 测试                                                            | MetricPlanServiceTest +115、MetricPlanDomainServiceTest +183、CatalogServiceTest +34、新增 RecalcTest 153 行 |

## 风险 & 缓解

- getPage 读接口触发写入（惰性初始化）→ 幂等 + canRead 门槛，并发下 count 判空可能重复插入，
  与目录初始化采用同一幂等模式（可接受，如需强一致可后续加唯一键）。
- 历史数据 flags 为 null → update 逻辑使用 null 安全写法（已修 NPE 隐患）。

## 跨仓影响

无。
