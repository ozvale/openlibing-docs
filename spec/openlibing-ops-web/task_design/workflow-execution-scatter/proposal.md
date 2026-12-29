# workflow-execution-scatter — 需求说明

> 流程模式：Full
> 业务仓：`openlibing-ops-web`
> 关联需求：https://gitcode.com/openlibing/openlibing-ops/issues/433
> 当前状态：已实现并合入 `main`

## 需求背景

/ops 运营看板的 GitHub PR 门禁页只有 Workflow 级别的耗时趋势，无法下钻查看某一次 Workflow 执行的排队、运行时间，也看不到失败重试的分布。本需求在趋势区新增 Workflow 级 E2E 散点图，并把单次执行的 Attempt 摘要和全量 Job 列表放到同一抽屉中，回答“什么时候执行、哪一步慢、是否重试、哪些 Job 成功或失败”。

## 功能范围

- 位置与筛选：在 GitHub 看板的 Workflow 趋势卡片下方（两张趋势图之后）新增「Workflow执行散点图」。散点图不增加自己的筛选器，复用父级的日期范围、代码仓、状态和 Workflow 选择。`workflowSelected` 最多保留 50 项；父组件在选择超出上限时提示并截断，超出部分不进入趋势图或散点图。
- 数据口径：每个散点表示一次 Workflow attempt（含重试）。同一 `workflowName` 的点属于同一系列。X 轴使用 `startTime` 的时间轴，标签为 `MM-DD HH:mm`。Y 值取当前指标：E2E执行时长（默认）、排队时长或执行时长，单位分钟。`startTime` 无效或当前指标的值为空、非有限的点不绘制。
- 请求条件：`startDate`、`endDate`、`workflowNames` 非空，且 `repoIds` 不是显式空数组时才请求。`repoIds` 为 `undefined` 时不是阻止条件，也不会下发到请求体；`status` 为 `undefined`、`null`、空字符串或 `all` 时不下发。实际看板未选代码仓时会清空 `workflowSelected`，因此不会发起散点请求。
- 请求与并发：切换筛选或打开/刷新看板时只采用最新一次响应，过期响应不得覆盖当前结果；请求失败时复位为空态，由统一 HTTP 拦截器提示错误。切换指标、显示 tooltip 不重新请求接口。
- 图表交互：支持横向、纵向滚轮缩放和拖拽平移（两个 `inside` dataZoom），不显示滑块。图例显示在当前图表底部，不跨过卡片左右边界。
- Tooltip：展示 Workflow 名称、`#运行ID`、`#attempt (总重试 N 次)`、运行状态、运行日期、E2E/排队/执行三项时长；当前指标高亮，状态按成功、失败、跳过、取消、启动失败、需要操作、排队、进行中等颜色区分。所有动态文本必须 HTML 转义。
- 数据截断：接口返回 `truncated=true` 时在图表上方显示提示「仅展示最近部分运行点，请缩小时间范围或减少 Workflow 选择」，不静默截断。
- 空态与加载：请求期间显示 loading。已选择 Workflow、非加载中且当前指标没有可绘制点时显示「暂无数据」；未选择 Workflow 时不显示空态。
- 点击散点：打开 `Attempt` 详情抽屉，独立按 `repoId`、`runId`、`runAttempt` 查询 Attempt 摘要；同时按相同参数分页查询该 Attempt 的全部 Job。两个请求互不等待，任一失败不阻塞另一个区块。
- Attempt 摘要：展示状态、运行ID、attempt / 重试次数、所属 PR、创建/启动/结束时间、E2E/排队/执行时长。链接只允许 `http:`、`https:`；外链使用 `noopener noreferrer`。摘要为空时展示「暂无 attempt 信息」，Job 列表仍保持可用。
- Job 列表：展示该 Attempt 的 Job 名称（可点击代码仓链接）、状态、排队/执行时长及创建/开始/结束时间；每页 20 条。Job 名称过长时省略，分页器左右和底部保留 16px 留白。沿用既有 Job 链接安全降级与状态样式，不新增 attempt 列，也不做继承 Job 的额外推导。
- 刷新联动：运维看板 Job 阈值配置成功后同时调用 `github-chart.refresh()` 与 Job 表刷新。如果 Workflow 选择未变化，散点图仍显式刷新；如果 Workflow 选择变化，则由筛选 watch 自动重新加载。
- 不在本次范围：后端接口、数据库和权限调整；新增全局筛选；把全部 Attempt 画到趋势图中；替换旧的 `workflow-job-dialog` 或趋势图 Job 打开路径；Job 维度汇总表和阈值配置本身。

## 验收标准

- [x] 散点图位于 Workflow 趋势卡片内、两张趋势图下方；受父级 `chartShow` 控制，筛选区、趋势图及行为无回归。
- [x] 明确未选择代码仓或没有选中 Workflow 时不发起散点请求，也不显示空态；`repoIds` 缺省按接口约定处理，不误当作空数组。
- [x] 只对有效时间及当前指标有效值绘制散点；同 Workflow 同色、同系列，系列按 Workflow 名称排序，图例可滚动；切换指标沿用现有数据。
- [x] 运行日期为时间轴（`startTime`），标签为 `MM-DD HH:mm`；Y 轴从 0 开始且数据边界自然。横向/纵向都可滚轮缩放、拖拽，无滚动条。
- [x] Tooltip 含 `#运行ID`、`#attempt (总重试 N 次)`（注意空格）及三项时长；空值显示 `--`，未知状态保留原文；Workflow、运行日期、状态等动态文本全部转义。
- [x] `truncated=true` 出现约定提示；接口失败或返回无有效点时清空图表并展示空态，过期响应不会覆盖新选择。
- [x] 点击散点打开抽屉；摘要按 attempt 查询、Job 列表按相同参数查询；参数变化时只采用最新摘要响应。
- [x] 摘要标题优先 `attempt.workflowName`，其次散点所属 workflowName，再兜底「Workflow Attempt 详情」；摘要含状态及所有约定字段，数值使用统一格式化。
- [x] 摘要中的运行ID、PR、Job 名称等链接拒绝 `javascript:`、`data:` 等非 http(s) 地址；外链带 `noopener noreferrer`。
- [x] 抽屉中的 Job 表格支持服务端分页（20 条/页）、`small` 分页器、Job 名称固定左列；Job 链接、状态徽标和未知状态回退均正确。
- [x] 阈值配置成功后看板重新请求散点数据；Workflow 选择变化时由筛选 watch 自动刷新，不依赖额外的 ready 状态。
- [x] 相关单测、类型检查通过，功能已合入 main。

## 风险与假设

- 本需求只消费既有接口，不做服务端实现；具体行为、字段和空态均以 `main` 代码为准。
- `workflowNames` 上限 50 由父级先约束，散点组件再 slice 一次作为防御；如需调整选择上限，需要同步更新 `WORKFLOW_SELECT_LIMIT` 与提示。
- X 轴使用原始 `startTime` 时间戳，Tooltip 的「运行日期」仍优先展示接口返回的 `runDate`，为空时回退 `startTime` 的 `YYYY-MM-DD`；不要将二者混为同一口径。
- 阈值配置刷新已接入：配置成功后重新请求散点数据；Job 维度汇总表有其独立需求与 spec，不在本文件展开。
