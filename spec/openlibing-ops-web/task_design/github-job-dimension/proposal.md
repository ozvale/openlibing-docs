# github-job-dimension — 需求说明

## 背景

GitHub PR 门禁看板已有代码仓 Workflow 指标汇总与 Job 明细下钻，但缺少按 Job 聚合的横向对比入口。本次在现有看板中新增“代码仓 Job 指标汇总”表，复用 `github-job-dimension` 与 `github-job-stat` category，不新增前端 API 函数。

## 范围

- 在 `openlibing-ops-web` 的 GitHub PR 门禁看板现有代码仓 Workflow 指标汇总表下方新增独立 Job 汇总表。
- 表格继承页面日期、代码仓、执行状态筛选，展示代码仓、Workflow、Job、运行次数、排队时长和执行时长分位指标。
- 支持 Workflow 名称和 Job 名称模糊筛选、服务端分页；代码仓、Workflow 名称和 Job 名称不开放排序，运行次数与时长指标保留排序。
- 点击大于 0 的运行次数，按当前行代码仓、Workflow 和 Job 精确下钻到既有 Job 明细弹窗。
- 行合并按代码仓、Workflow 的层级关系约束，避免同名 Workflow 跨代码仓合并；运行次数允许接口返回空值。
- Workflow 名称前展示后端返回的执行时长阈值；阈值配置成功后联动刷新趋势图、散点图和 Job 汇总表。
- 保持原有 Workflow 汇总及其下钻行为不变。

## 非目标

- 不新增后端接口、导出、列设置、趋势图或新的页面筛选器。
- 不修改权限、路由、数据模型和部署配置。
- 不修改原有工作区中的 `vite.config.ts`、`vite.config.local.ts`。

## 验收标准

1. 新表使用 `category='github-job-dimension'`，顶部条件只继承 `startDate/endDate/repoIds/status`，不自动串入顶部 `workflowNameLike` 或 `workflowNames`。
2. Workflow 名称筛选使用 `workflowNameLike`，Job 名称筛选使用 `jobNameLike`，两者独立生效；代码仓、Workflow 名称和 Job 名称无排序入口，其余排序使用接口白名单 `sortField` 与 `asc/desc`；分页默认 `page=1&pageSize=10`，可切换每页 20/50/100 条。
3. 指标字段与接口逐一对应，分钟值直接展示，空值显示 `--`；运行次数为 0 时显示 0 且不可下钻，为 `null` 时显示 `--` 且不可下钻。
4. 下钻使用 `category='github-job-stat'`，透传当前行 `repoId/workflowName/jobName`、`jobNameExact=true` 及页面日期、状态；精确 Job 下钻不显示明细表 Job 名称筛选。
5. 日期、代码仓、状态变化后，新表回到第 1 页并按新条件查询；加载、空态、失败沿用 `base-table` 和统一拦截器。
6. Workflow 行合并不得跨越代码仓边界，后续列的合并范围必须受前列层级约束。
7. `minDurationSeconds` 有值时在 Workflow 名称前展示 `≥Ns 计入`；阈值配置成功后刷新趋势图、散点图和 Job 汇总表，且不重复请求散点数据。
8. 相关 Vitest、类型检查和构建通过，原有 GitHub 看板测试无回归。

## 流程与关联

- 流程模式：Standard。
- 业务 Issue：https://gitcode.com/openlibing/openlibing-ops/issues/433
- 业务 PR：https://gitcode.com/openlibing/openlibing-ops-web/merge_requests/277
