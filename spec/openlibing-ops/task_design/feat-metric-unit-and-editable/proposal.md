# feat-metric-unit-and-editable

## 需求

度量指标模块（度量指标策划 `pq_metric_plan`、度量指标达成情况 `qa_metric`）：

1. `qa_metric` 表新增 `unit` 字段（与 `pq_metric_plan.unit` 定义一致）；
2. 目标值与实际值仅存数值，单位剥离后单独存储；
3. 策划指标修改按字段级可编辑规则控制：非系统指标（`customFlag != 0`）所有字段可编辑；系统指标（`customFlag = 0`）`editableFlag = 1` 仅目标值、状态、责任人可编辑，`editableFlag != 1` 仅状态、责任人可编辑，不可编辑字段忽略请求值保留原值；编辑目标值且状态未被人工修改（`manual_status_flag=0`）时按点灯算法重算状态；
4. 同步更新对应接口文档。

## 验收标准

- [x] `V20261203__quality_basic.sql` 追加 `qa_metric.unit` 列（VARCHAR(32)）
- [x] 策划表初始化/同步/新增/修改链路：目标值与实际值入库前剥离尾部单位，`unit` 单独存储
- [x] 达成情况同步链路：`unit` 取来源 `unit`，目标值与实际值剥离单位入库
- [x] 策划修改：字段级可编辑规则（非系统指标全字段可编辑；系统指标按 editableFlag 限制目标值/状态/责任人）；系统指标编辑目标值且 `manual_status_flag=0` 时重算状态，自动重算不标记人工修改
- [x] 相关单测通过（62 个用例），`spotless:apply` 完成
- [x] `metric-plan-api.md`、`metric-api.md` 同步更新

## 影响范围

- 业务仓 `openlibing-ops`：SQL、PqMetricPlan/QaMetric 实体与 Mapper XML、MetricPlanSaveReq、QaMetricResp、ProductQualityMetricPlanService、ProductQualityMetricPlanDomainService、QaMetricDomainService、新增 MetricValueUtil、相关单测
- 文档仓 `openlibing-docs`：`task_design/feat-product-quality-planning/metric-plan-api.md`、`task_design/feat-product-quality-assessment/metric-api.md`

## 设计要点（简版）

- 单位剥离工具 `MetricValueUtil.stripUnit`（infrastructure/util）：正则剥离尾部常见单位（`%`、`min`、`分钟`、`s`、`秒`、`小时`、`天`、`KLOC` 等），不匹配单位结尾的文本原样保留，避免破坏非数值内容。
- 状态重算条件与 `manual_status_flag` 语义修正：自动重算的状态不属于人工修改（保留原标记），保证"编辑目标值 → 重算"可重复触发；仅人工指定状态与原值不同时才置 `manual_status_flag=1`。
- 字段级可编辑在后端服务端强制执行：不可编辑字段直接忽略请求值（不复制到更新对象），SQL 按非空字段更新，原值自然保留；服务端不整条拒绝修改。
- 历史存量数据无需数据订正：下次同步会按新规则自动刷新目标值/实际值（目标值受人工修改保护除外）。
