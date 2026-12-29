# workflow-execution-scatter — 实现与验证清单

> 业务仓：`openlibing-ops-web`
> 关联需求：https://gitcode.com/openlibing/openlibing-ops/issues/433
> 状态：已实现并合入 `main`

## 1. 基线与类型

- [x] 基于 `main` 创建需求开发分支并完成实现。
- [x] 在 `src/types/github.ts` 增加 `GithubScatterMetric`、`GithubScatterParams`、`GithubScatterPoint`、`GithubScatterResp`、`GithubWorkflowAttemptParams`、`GithubWorkflowAttemptData`；保留 `GithubWorkflowJobRow`，并确认 `jobUrl` 可为 `null`。
- [x] 可空字段约定：`runAttempt`、`retryCount`、时长、`status`、`htmlUrl`、`createdAt` 等按接口可空；`startedAt`、`endedAt`、`relatePr`、`relatePrUrl` 为字符串。

## 2. 接口与配置

- [x] 在 `src/api/dashboard/github.ts` 新增 `getGithubScatter`（`POST /ops/github/scatter`）和 `getGithubWorkflowAttempt`（`GET /ops/github/workflow-attempt`），请求体和查询参数按接口约定传递。
- [x] 复用既有 `getGithubChart`、`getWorkflowRunList`、`fetchWorkflowList`、`getCommonDetail`，不修改服务端或数据库。
- [x] 调整 `src/views/dashboard/github/config.ts` 中的 Job 列配置，Job 名称固定左列且 `minWidth` 为 240；移除无用字段后 Job 链接与可空类型保持一致。
- [x] `BaseLink` 支持可空 `href`/`text`，使用 `isSafeHttpUrl` 仅放行 `http:`/`https:`；新窗口链接带 `noopener noreferrer`。

## 3. 散点图

- [x] 新增 `src/views/dashboard/github/scatter-utils.ts`，实现指标配置、点数过滤、按 Workflow 分组、`buildGithubScatterOption` 与 `formatGithubScatterTooltip`。
- [x] X 轴使用 `startTime` 时间戳（`type: 'time'`），标签为 `MM-DD HH:mm`，Y 轴 `min: 0`。
- [x] 配置横向和纵向两个 `inside` dataZoom，支持滚轮缩放与拖拽平移；不渲染滑块/滚动条。网格边距、图例位置和 X/Y 轴标签不再裁切。
- [x] Tooltip 使用 `#运行ID`、`#attempt (总重试 N 次)`（保留约定空格），展示状态、运行日期及三项时长；当前指标加粗，空值显示 `--`，所有动态文本 `escapeHtml`。
- [x] 卡片展示截断提示文案「仅展示最近部分运行点，请缩小时间范围或减少 Workflow 选择」；`truncated` 为真时出现提示。
- [x] 空态条件为 `workflowNames.length > 0 && !loading && !hasData`；无 Workflow 选择时不显示空态；请求期间显示 loading，失败时复位为空态，过期响应不覆盖新结果。
- [x] 切换指标只重算 option，不重新请求接口；点击散点从 `params.data.point` 取得原始数据并打开抽屉。
- [x] 新增 `github-scatter-chart.vue` 并嵌入 `github-chart.vue` 的趋势卡片（两张趋势图下方）；不增加组件内筛选器或 `ready` 状态。
- [x] `github-chart.vue` 超过 `WORKFLOW_SELECT_LIMIT = 50` 时告警并截断 `workflowSelected`；散点组件对请求参数再次 `slice(0, 50)`。
- [x] 散点请求门控与参数：日期、`workflowNames` 为空或 `repoIds` 是显式空数组时不请求；`repoIds === undefined` 不当成空数组；`status` 为空或 `all` 时不下发。
- [x] 通过 `defineExpose({ refresh: loadScatter })` 暴露刷新方法；父级 `refresh()` 在 Workflow 选择未变化时显式刷新散点，选择变化时依赖筛选 watch 重新请求。
- [x] 共享的 `.chart-item` 样式在 `src/views/dashboard/style.less` 中维护，由实际使用它的 `metric-chart.vue` 与 `github-scatter-chart.vue` 各自在 scoped 样式中引入，不全局引入。

## 4. Attempt 抽屉

- [x] 新增 `workflow-attempt-drawer.vue`，通过 `append-to-body`、`destroy-on-close` 和 `size="max(90vw, 1080px)"` 挂载；标题优先使用接口返回的 `workflowName`，其次父级传入的 workflowName，最后回退「Workflow Attempt 详情」。
- [x] 抽屉副标题使用实际请求参数 `#runId · attempt #runAttempt`，不因摘要尚未返回而缺失。
- [x] 详情请求与 Job 表请求并行、互不阻塞；`attemptReqId` 丢弃过期响应；错误或空数据时显示「暂无 attempt 信息」。
- [x] 摘要九项字段：运行ID、attempt / 重试次数、所属 PR、创建/启动/结束时间、E2E/排队/执行时长；使用 `formatValue` 与 `formatFloat(..., { digits: 2, unit: ' min' })`。
- [x] `BaseLink` 用于运行详情、PR、Job 链接；不安全的 URL 降级为纯文本。外链 target 与 rel 属性符合安全编码规范。
- [x] 状态名称由 `workflowStatusMap` 回退到原始状态，Job 状态徽标在映射存在时使用 label/class、否则展示原始文本。
- [x] 抽屉内嵌既有 `BaseTable`：`getCommonDetail`、`category='github-workflow-job'`、`:key="tableKey"`（repoId-runId-runAttempt）、`pageSize: 20`、`small` 分页、无边框；Job 名称列 `minWidth: 240`、`fixed: 'left'`。
- [x] 分页器左右、底部保留 16px 留白。

## 5. 后续 main 集成

- [x] 阈值配置成功后，`github-dashboard.vue` 的 `handleConfigSuccess()` 调用 `chartRef.value?.refresh()` 与 `jobTableRef.value?.refresh()`。
- [x] `github-chart.vue` 在 `refresh()` 中重新拉取 Workflow 选项；Workflow 选择未变化时显式调用 `scatterRef.value?.refresh?.()`。
- [x] 检查 `.chart-item` 抽离后只由实际使用组件 scoped 引入，移除全局引入；业务代码无注释和无用样式。

## 6. 测试与质量门禁

- [x] `src/api/dashboard/__tests__/github.test.ts`：scatter POST 与 workflow-attempt GET 的请求方法、路径、参数断言。
- [x] `src/views/dashboard/github/__tests__/scatter-utils.test.ts`：分组、时间轴、过滤、双轴缩放、tooltip 转义/高亮和空值单测。
- [x] `src/views/dashboard/github/components/__tests__/github-scatter-chart.test.ts`：无选择和空态门控、请求与指标重绘、点击打开抽屉、截断与刷新路径测试。
- [x] `src/views/dashboard/github/components/__tests__/workflow-attempt-drawer.test.ts`：摘要字段、标题 fallback、安全链接、Job 参数、空态/加载、时长空值、未知状态、竞态响应测试。
- [x] `src/views/dashboard/github/components/__tests__/github-chart.test.ts`：超过 50 项选择截断、父级 refresh 与散点刷新联动测试。
- [x] `src/views/dashboard/github/__tests__/github-dashboard.test.ts`：阈值配置成功触发散点图和 Job 表刷新。
- [x] 相关 Vitest 测试通过，`npm run type-check` 通过。
- [ ] Phase 5 归档：`archive.md` 已创建，待 docs PR 合入后勾选。
