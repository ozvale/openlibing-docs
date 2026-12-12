# feat-metric-plan-init-sync（度量指标策划接入基础指标初始化与手动同步）

## 需求背景

质量策划基础指标（pq_basic_metric）已由定时同步任务按项目维度维护实际值与点灯状态。
度量指标策划（pq_metric_plan）需要与之打通：查询为空时自动初始化、目录初始化时同步初始化、
提供手动同步接口，且人工修改过的目标值/实际值不被同步覆盖。

## 功能描述

1. pq_metric_plan 新增字段：light_algorithm、unit、manual_target_flag、manual_actual_flag、
   custom_flag（0-否 1-是 默认是）、editable_flag、trimmable_flag；删除 metric_attribute、
   it_actual_value。DDL 追加至 V20261203__quality_basic.sql。
2. `/metric-plans/getPage` 查询为空时惰性初始化：按项目 ID 优先取 pq_basic_metric 项目行
   （含同步后的实际值/状态），缺失回退 basic 定义 16 行（实际值/状态留空），幂等。
3. `/catalogs/init` 目录初始化事务内追加指标初始化（各自幂等）。
4. 新增 `POST /metric-plans/sync` 手动同步：刷新非自定义（custom_flag=0）指标的定义字段与
   同步值；manual_target_flag=1 的行不覆盖目标值，manual_actual_flag=1 的行不覆盖实际值。
5. `/metric-plans/update`：目标值/实际值变化自动置位人工修改标志；非自定义指标修改实际值时
   调用 recalculateStatus（复用定时任务点灯规则函数）重算状态。
6. 人工新增指标默认 custom_flag=1（自定义，不受同步影响）。

## 验收标准

- [x] getPage 空数据自动初始化且幂等
- [x] catalogs/init 一并初始化指标
- [x] 手动同步不覆盖人工修改的目标值/实际值，custom_flag=1 行整行跳过
- [x] update 非自定义指标改实际值自动重算状态并置位人工标志
- [x] 相关单测 81 个通过，spotless/checkstyle/spotbugs/pmd 门禁通过

## 影响范围

- 业务仓 `openlibing-ops`：15 个文件 +908/-28（commit 38c62250）。
- 文档仓 `openlibing-docs`：本 spec + feat-basic-metric-sync design.md 同步。
