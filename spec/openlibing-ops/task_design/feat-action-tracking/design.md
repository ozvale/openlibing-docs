# feat-action-tracking — 技术设计

## 方案概述

新增质量策划措施跟踪模块（`pq_action_tracking` 表 + 四层代码），通过 source（来源字符串）+ source_id 与来源表（`pq_historical_experience` / `pq_quality_objective`）绑定，实现双向字段映射联动；质量评估闭环表 `qa_action_closure` 新增 custom_flag + source_id，评估侧提供按报告手动同步接口与闭环率统计接口。

## 架构决策

1. **新表 `pq_action_tracking`**（库名 `openlibing_quality` 前缀按 Mapper 约定）：
   - 核心列：project_id, milestone_id, milestone_name, source(VARCHAR(255)，直接存储来源描述字符串), source_id, problem_risk_case, measure, owner_name, planned_finish_time, status, progress(DECIMAL(5,2)), progress_description, actual_close_time, custom_flag(TINYINT NOT NULL DEFAULT 1，同步行写 0), create_by/create_time/update_by/update_time/deleted
   - 索引：idx(project_id, milestone_id, deleted)、idx(source_id)
   - 实体继承 PqBaseModel；Mapper 显式 XML 不继承 BaseMapper。
2. **来源绑定与一致性**：source 为来源描述字符串（历史经验/目标差距各自常量），source_id 为来源行主键。联动实现放在 app 服务层调用统一的措施跟踪联动方法（`ProductQualityActionTrackingDomainService`）：
   - 措施跟踪 update（custom_flag=0 行）→ 按 source/source_id 回写来源行映射字段（actual_close_time 仅存跟踪表，不回写）
   - 历史经验/目标差距 update/delete/batchDelete → 按 source 字符串 + source 行 ID 联动更新/逻辑删除跟踪行（同步行 custom_flag=0；无关联行时跳过，下次手动同步补齐）
   - 手动同步（里程碑维度，参照 ProductQualityMetricPlanService.sync）：刷新存量同步行映射字段、补齐新增来源行、清理来源已删除的同步行；自定义行（custom_flag=1）不动。实际关闭时间刷新规则：同步刷新时状态为"关闭"（含 CLOSE/关闭/已完成关闭语义按 CLOSE 精确匹配）且原值为空则写入当前时间；状态非关闭且本次同步导致状态变化则置空。
   - 分页查询空数据自动初始化：getPage 统计里程碑内有效数据总数为 0 时，自动执行一次同步初始化（等同手动同步逻辑，操作人取当前请求用户），初始化后重新统计与查询返回；已有数据时不触发。
3. **评估对接**：`qa_action_closure` 新增 source_id/custom_flag 两列（不加 source_type，来源统一为质量策划措施跟踪）；POST /sync?reportId：按报告 milestoneId 查措施跟踪行 → 已有同步行刷新、缺失插入（custom_flag=0）、跟踪侧已不存在的同步行逻辑删除，自定义行保留；同步行 update 仅允许覆盖 impact，delete 拒绝；同步逻辑同时接入质量评估定时任务编排（`QaActionClosureSyncTask` 实现同步任务扩展点，操作人 SYSTEM，未关联里程碑的报告跳过）。
4. **统计接口**（QaActionClosureController）：GET /closure-stats?reportId：total/closed(状态=CLOSE)/closureRate/light(100% 关闭=GREEN 否则 RED)。~~按里程碑统计 /milestone-stats~~ 按用户要求已取消，不开发。
5. **权限与返回**：沿用 ProductQualityPermissionService.canRead/canWrite + Result/PageResult；写操作一律 POST + @RequestParam（项目约定）；定时/调度无关，成功场景返回 code=200。

## 涉及文件

| 文件                                                                                                                  | 操作      | 说明                                             |
| --------------------------------------------------------------------------------------------------------------------- | --------- | ------------------------------------------------ |
| src/main/resources/sql/V20261221__quality_action_tracking.sql                                                         | 新增      | pq_action_tracking 建表 + qa_action_closure 加列 |
| domain/model/productquality/PqActionTracking.java                                                                     | 新增      | 实体                                             |
| domain/mapper/productquality/PqActionTrackingMapper.java + resources/mapper/productquality/PqActionTrackingMapper.xml | 新增      | 显式 SQL                                         |
| app/service/productquality/ProductQualityActionTrackingService.java                                                   | 新增      | 编排 + 权限 + 联动                               |
| domain/service/productquality/ProductQualityActionTrackingDomainService.java                                          | 新增      | 同步/联动/CRUD                                   |
| api/request/productquality/ActionTrackingSaveReq.java、api/response/productquality/ActionTrackingResp.java            | 新增      | 请求/响应                                        |
| api/controller/productquality/ProductQualityActionTrackingController.java                                             | 新增      | /projects/product-quality/action-trackings       |
| app/service/productquality/ProductQualityHistoricalExperienceService.java                                             | 修改      | update/delete/batchDelete 联动                   |
| app/service/productquality/ProductQualityObjectiveService.java                                                        | 修改      | update/delete/batchDelete 联动                   |
| domain/model/qualityassessment/QaActionClosure.java + api/request/response                                            | 修改      | customFlag/sourceId                              |
| domain/mapper/qualityassessment/QaActionClosureMapper.java + XML                                                      | 修改      | 加列 SQL                                         |
| app/service/qualityassessment/QaActionClosureService.java + DomainService                                             | 修改      | 同步行编辑/删除规则 + sync + 统计                |
| api/controller/qualityassessment/QaActionClosureController.java                                                       | 修改      | /sync、/closure-stats                            |
| 相关单测（src/test）                                                                                                  | 新增/修改 | 同步与联动规则测试                               |

## 风险 & 缓解

- 目标差距行全部同步可能产生大量跟踪数据 → 同步幂等、仅存量刷新 + 增量插入，可重复执行。
- 状态枚举不统一（来源自由文本）→ 闭环判定按 CLOSE 精确匹配，其他值均视为未关闭。
- 跨模块联动在同一事务内完成，失败整体回滚。

## 跨仓影响

无外部接口契约变化；仅 openlibing-ops 单仓内部接口新增。
