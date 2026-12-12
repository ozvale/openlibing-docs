# feat-quality-schedule-controllers — 实现任务

- [x] 删除 `QualityAssessmentSyncJob` 定时任务类
- [x] 新建 `api/controller/qualityschedule/` 包与 `QualityAssessmentTaskController`
- [x] 编排逻辑迁移至 `QualityAssessmentSyncService`（灰度跳过 + 成功/失败汇总）
- [x] 基础指标同步控制器迁入新包并重命名为 `QualityPlanningTaskController`（URL 不变）
- [x] 新增 `QualityAssessmentSyncServiceTest`（7 个用例）
- [x] spotless/checkstyle/spotbugs/pmd 门禁通过
- [x] 更新 openlibing-docs 模块文档（4 个 api 文档 + design.md）
