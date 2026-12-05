# feat-metric-plan-init-sync — 实现任务

- [x] DDL：pq_metric_plan 增 7 列（light_algorithm/unit/manual_target_flag/manual_actual_flag/custom_flag/editable_flag/trimmable_flag）删 2 列（metric_attribute/it_actual_value）
- [x] 实体/Req/Resp/Mapper XML 同步增删列；新增 insertBatch 与 updateSyncFieldsById
- [x] recalculateStatus 公共点灯重算方法（16 个指标分支，复用既有规则函数）
- [x] getPage 惰性初始化（项目行优先回退 basic，幂等）
- [x] catalogs/init 事务内追加指标初始化
- [x] POST /metric-plans/sync 手动同步（人工修改保护 + custom_flag 跳过）
- [x] /metric-plans/update 人工标志自动置位 + 非自定义改实际值重算状态
- [x] 单测 81 个通过；spotless/checkstyle/spotbugs/pmd 门禁通过
