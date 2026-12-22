# feat-action-tracking（质量策划措施跟踪建设 + 质量评估措施闭环对接）

## 需求背景

Issue #468（https://gitcode.com/openlibing/openlibing-ops/issues/468）【蓝区质量管理】：

- 第 1 点（度量指标策划对接工程安全运营看板）已实现，不在本次范围。
- 第 3 点：质量策划新增"措施跟踪"功能模块，数据来源于"历史经验导入"与"目标差距分析及分解"。
- 第 2 点：质量评估"措施闭环情况"对接策划措施跟踪，依赖第 3 点，最后开发。

## 功能描述

### 质量策划-措施跟踪模块（productquality 包，Issue 第 3 点）

- 新增功能模块：手动同步、分页查询、详情查询、修改。
- 手动同步：按里程碑从 `pq_historical_experience`（历史经验导入，全部行）与 `pq_quality_objective`（目标差距分析及分解，全部行）拉取数据生成/刷新措施跟踪同步数据。
- 表格字段映射（来源 1=历史经验导入 / 来源 2=目标差距分析及分解）：
  - 来源：固定文案（公共策划->Step1 策划导入->质量策划导入->历史经验导入 / 公共策划->Step2 目标与风险策划->目标策划->目标差距分析及分解）
  - 问题/风险/案例：experienceName / gapRiskAnalysis
  - 措施：implementationMeasure / keyMeasure
  - 责任人：ownerName / measureOwner
  - 计划解决时间：plannedFinishTime / plannedFinishTime
  - 状态：status / completionStatus
  - 进展说明：progressDescription / progressDescription
  - 进展：progress / progress
  - 实际关闭时间：状态变为"关闭"的时间；状态重新打开时置空
- 除"来源"外其他字段支持修改；来源与来源行绑定不允许修改。
- 三个模块（措施跟踪、历史经验导入、目标差距分析及分解）数据保持一致：
  - 修改措施跟踪同步行 → 回写来源行对应映射字段
  - 修改历史经验/目标差距行 → 联动更新措施跟踪关联行映射字段
  - 删除历史经验/目标差距行 → 措施跟踪对应同步行逻辑删除

### 质量评估-措施闭环对接（qualityassessment 包，Issue 第 2 点）

- `qa_action_closure` 新增 `custom_flag`（0-否同步或初始化维护，1-是默认值）及来源绑定字段。
- 评估侧新增手动同步接口：按 reportId 定位报告所属里程碑，从措施跟踪表拉取数据按字段映射写入闭环表（custom_flag=0），已有同步数据刷新、来源已删除的同步数据清理、自定义数据保留。
- 字段映射：措施描述←措施、状态←状态、问题/风险描述←问题/风险/案例、影响←（无来源，支持手动编辑）、措施计划←进展说明、责任人←责任人。
- 同步数据（custom_flag=0）不允许删除；修改时仅允许编辑"影响"字段，其余字段保留原值。
- 新增闭环率统计接口：close/所有；整体评估结论点灯：100% 关闭=绿灯，否则红灯。
- 新增按里程碑统计质量策划措施跟踪数据的接口。

## 验收标准

- [ ] 新增 `pq_action_tracking` 建表 SQL（独立 .sql 文件）及 `qa_action_closure` 字段新增 SQL
- [ ] 措施跟踪手动同步/查询/修改接口按映射规则工作
- [ ] 三个模块双向数据一致性联动生效
- [ ] 评估侧手动同步接口按映射写入/刷新/清理闭环数据
- [ ] 同步闭环数据不可删除、仅"影响"可编辑
- [ ] 闭环率统计与点灯规则正确
- [ ] 相关单元测试补充并通过

## 影响范围

- 业务仓 `openlibing-ops`：productquality 包（新增模块 + 历史经验/目标差距服务联动改造）、qualityassessment 包（闭环表字段 + 同步/统计接口）、resources sql/mapper。
- 本轮开发完成后不提交代码（用户要求）；spec 归档走 openlibing-docs PR（Phase 5 用户触发）。
