# feat-action-tracking — 实现任务

## 进度: 11/11 complete

- [x] Task 1: 新增 SQL 文件 V20261221__quality_action_tracking.sql（pq_action_tracking 建表（source 为字符串来源）+ qa_action_closure 加列 custom_flag/source_id）
- [x] Task 2: 措施跟踪模块四层代码（实体/Mapper+XML/DomainService/AppService/Controller/Req/Resp），含手动同步、分页查询、详情、修改（来源不可改、同步行回写来源表、实际关闭时间规则）
- [x] Task 3: 历史经验导入/目标差距分析及分解 update/delete/batchDelete 联动措施跟踪（更新映射字段/逻辑删除）
- [x] Task 4: qa_action_closure 实体/Mapper/XML/Req/Resp 加列改造（custom_flag/source_id，无 source_type），同步行（custom_flag=0）编辑仅允许 impact 与删除拦截
- [x] Task 5: 评估侧手动同步接口（POST /sync?reportId）+ 闭环率统计（/closure-stats）；/milestone-stats 按用户要求已取消，不开发
- [x] Task 6: 单元测试补充（同步幂等/映射/联动/编辑删除规则/统计），相关测试全部通过
- [x] Task 7: 编译 + 相关单测运行验证 + AI 自检清单（按用户要求本轮不提交代码，Phase 4 待用户自测确认后触发）
- [x] Task 8: 分页查询空数据自动初始化（等同手动同步）+ 应用服务单测（2 个用例）+ 接口文档更新，42 个相关测试全部通过
- [x] Task 9: 措施闭环同步接入质量评估定时任务编排（QaActionClosureSyncTask + QaActionClosureService.syncAsSystem，未关联里程碑跳过）+ 单测（2 个用例）+ 文档更新
- [x] Task 10: 里程碑实际结束时间非空跳过同步：ProductQualityMilestoneDomainService.isFinished 判断（actual_time 非空），接入 productquality（措施跟踪/度量指标策划的 sync 与分页惰性初始化）、qualityassessment（质量目标/质量要求/度量指标/交付件共享 sync 入口 + 措施闭环 sync/syncAsSystem），编排侧经各任务 syncAsSystem 自动生效；新增 5 个跳过单测并回归通过，更新 4 份 API 文档
- [x] Task 11: pq_metric_plan 新增状态修改原因字段（V20261222__pq_metric_plan_status_reason.sql，默认 null）：实体/Mapper XML（查询列/插入/单条更新/恢复状态默认值时清空）/MetricPlanSaveReq/MetricPlanResp 适配；修改接口人工改状态（请求状态与原值不同）时原因必填，未改状态时保留原值；新增 2 个单测并调整既有 2 个用例，回归通过；更新 metric-plan-api.md

