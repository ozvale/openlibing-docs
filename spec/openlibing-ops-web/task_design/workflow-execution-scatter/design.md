# workflow-execution-scatter — 技术设计

## 方案概述

在现有 `GithubChart`（GitHub 看板趋势区）中嵌入独立的 `GithubScatterChart` 组件：沿用父级的日期、仓库、状态与 Workflow 选择，直接调用现有 `POST /ops/github/scatter`；点击散点打开 `WorkflowAttemptDrawer`，抽屉内并行请求 Attempt 摘要与既有 Job 分页表。散点图的纯函数（分组、ECharts option、tooltip）抽到 `scatter-utils.ts`，便于对时间轴、缩放、空值和转义做单测。

## 开发基线与范围

- 业务仓：`openlibing-ops-web`
- 需求关联：https://gitcode.com/openlibing/openlibing-ops/issues/433
- 当前状态：功能已实现并合入 `main`，包含阈值配置成功后的看板刷新。
- 测试文件：`src/api/dashboard/__tests__/github.test.ts`、`src/views/dashboard/github/__tests__/scatter-utils.test.ts`、`src/views/dashboard/github/components/__tests__/github-chart.test.ts`、`github-scatter-chart.test.ts`、`workflow-attempt-drawer.test.ts`、`src/views/dashboard/github/__tests__/github-dashboard.test.ts`。

## 关键决策

### 1. 散点图嵌入趋势区，复用筛选

- `GithubChart` 的筛选区不变；`workflowSelected` 是唯一选择源。超过 `WORKFLOW_SELECT_LIMIT = 50` 时由父级提示并截断，散点组件请求前再 `slice(0, 50)` 防御。
- 模板中 `<GithubScatterChart ref="scatterRef" class="mt-6" :chart-params="chartParams" :workflow-names="workflowSelected" />` 放在两张趋势图之后、`v-show="chartShow"` 容器内。组件随筛选条件展示/隐藏，但不修改趋势图。
- 散点图不引入 `ready` / `workflowOptionsReady` 门控，也不依赖趋势图防抖。筛选变化由 `watch(queryKey, loadScatter, { immediate: true })` 触发；直接刷新由组件自身的 `refresh()` 完成。
- `refresh()` 先记录当前 `workflowSelected` 的 JSON，再重新拉取 Workflow 选项：选择不变时调用 `scatterRef.value?.refresh?.()`；选择变化时由 child watch 自然重新请求。这样阈值配置成功后即使筛选不变，显式刷新仍有效。

### 2. 散点请求与并发

- 请求前门控：

```ts
!startDate ||
  !endDate ||
  (repoIds && repoIds.length === 0) ||
  workflowNames.length === 0;
```

命中时调用 `resetScatter()`清空 points、truncated 和 loading，不请求接口。`repoIds === undefined` 不阻止请求，也不会写入请求参数；实际看板未选择仓库时父级会清空 workflow 选择。`status` 为 `undefined`、`null`、`''` 或 `'all'` 时不传。

- 请求参数只在非空时带 `repoIds` 的浅拷贝和 `workflowNames` 的前 50 项；起止日期必传。
- 每次加载和渲染都递增自己的序号：`requestSeq` 丢弃过期响应，`renderSeq` 丢弃过期的异步渲染。错误分支仅 `resetScatter()`，不额外弹出重复提示。
- 组件 `defineExpose({ refresh: loadScatter })`，供父级在阈值配置成功后调用。

### 3. 纯函数与 ECharts 配置

- `src/views/dashboard/github/scatter-utils.ts` 导出：
  - `GITHUB_SCATTER_METRICS`：`e2eMin` = E2E执行时长、`queueMin` = 排队时长、`execMin` = 执行时长。
  - `formatGithubScatterTooltip(params, metric = 'e2eMin')`：返回 ECharts `tooltip.formatter`，只负责 HTML 与空值格式。
  - `buildGithubScatterOption(points, metric)`：过滤、分组、构造 series 与坐标轴。
- 过滤与分组：
  - `startTime` 无效或当前指标为 `null`/非有限的点丢弃。
  - 按 `workflowName` 分组，series 按 Workflow 名稳定排序；每个散点的 `value` 为 `[dayjs(startTime).valueOf(), metricValue]`，原始 `point` 存在 `data.point` 供点击使用。
  - 颜色取 `CHART_COLORS` 循环；`symbolSize: 9`、`opacity: 0.82`、白边，`emphasis.scale: 1.7`。
- 坐标轴：`xAxis.type = 'time'`、`name: '运行日期'`、`boundaryGap: ['4%', '4%']`，`axisLabel.formatter` 为 `MM-DD HH:mm`；`yAxis.type = 'value'`、`min: 0`、`boundaryGap: [0, '4%']`、名称 `${label} (min)`。
- 布局：`grid = { left: 72, right: 72, top: 44, bottom: 72 }`，`legend = { type: 'scroll', bottom: 12, itemWidth: 9, itemHeight: 9, itemGap: 14 }`。
- 缩放：x、y 各一个 `dataZoom`，`type: 'inside'`、`filterMode: 'none'`；不创建 slider，不显示滚动条。鼠标滚轮按 ECharts 默认按轴缩放，支持拖拽平移。
- Tooltip：`confine: true`、`appendTo: 'body'`、内边距 `[10, 14]`、字号 12px、`extraCssText: 'max-height:60vh'`。内容顺序为 Workflow 名称（色点）、`#运行ID`、`#attempt (总重试 N 次)`、状态、运行日期、分隔线和 E2E/排队/执行时长；当前指标加粗。状态使用 `workflowStatusMap` 的英文 key 做颜色映射（成功、失败、跳过、取消、启动失败、需要操作、排队、进行中等），未知状态保留原文、默认灰色。动态文本经 `escapeHtml` 转义；空值经 `formatValue` / `formatFloat`，其中 `formatValue(null/''/undefined)` 为 `--`，`0` 正常显示。
- 运行日期优先 `point.runDate`，为空时用 `dayjs(startTime).format('YYYY-MM-DD')`；与 X 轴使用 `startTime` 时间戳是不同口径。

### 4. 图表组件状态

`GithubScatterChart` props 为 `{ chartParams: Omit<GithubChartParams, 'chartType'>; workflowNames: string[] }`。`metricType` 默认 `e2eMin`；`hasData` 基于当前指标是否至少有一个有效点；`showEmpty = workflowNames.length > 0 && !loading && !hasData`。`truncated` 时显示「仅展示最近部分运行点，请缩小时间范围或减少 Workflow 选择」。`ChartsUI` 高 540px，带 loading 和 `aria-label="Workflow执行散点图"`。显示 tooltip 不切换指标、不重新请求接口。`onPointClick` 从 `params.data.point` 和 `params.color` 组装抽屉数据；`onBeforeUnmount` 递增序号使未完成渲染失效。

### 5. Attempt 详情抽屉

- `WorkflowAttemptDrawer` props：`{ params: GithubWorkflowAttemptParams; workflowColor?: string; workflowName?: string }`；`defineModel` 的可见性必须由调用方提供；`el-drawer` 使用 `size="max(90vw, 1080px)"`、`append-to-body`、`destroy-on-close`。
- 标题：`attempt.workflowName?.trim() || workflowName?.trim()`；存在时 `${name} · Attempt 详情`，否则「Workflow Attempt 详情」。副标题以路由参数生成 `#运行ID · attempt #attempt`，不依赖异步摘要是否已经返回。
- 加载：watch `props.params`（immediate）；`attemptReqId` 递增并丢弃过期响应；请求失败将 `attempt` 置 `null`；loading 时摘要卡片显示遮罩。Job 表由自己的 `BaseTable` 请求加载，不被摘要请求阻塞。
- `tableKey` 为 `repoId-runId-runAttempt`，作为 `BaseTable` 的 `key`，attempt 切换时重建分页状态并避免旧请求结果串入。
- `BaseTable` 参数：`:columns="githubWorkflowJobColumns"`、`:request-api="getCommonDetail"`、`:init-params="{ category: 'github-workflow-job', repoId, runId, runAttempt }"`、`:pager-config="{ pageSize: 20 }"`、`pager-size="small"`、`:border="false"`，并带 `attempt-job-table` class。分页器留白为左右、底部各 16px。
- 列：`jobName`（`minWidth: 240`、`fixed: 'left'`）使用 `BaseLink` 渲染代码仓链接；`jobStatus`（`minWidth: 100`）在 `workflowJobStatusMap` 命中时渲染 `status-badge`，否则用原始文本或 `EMPTY_VALUE`；其余沿用既有 Job 时间、排队、执行时长列。`githubWorkflowJobColumns` 的 `jobUrl` 可为 `null`。

### 6. 摘要字段与空值

- 摘要栏有九项：运行ID、attempt / 重试次数、所属 PR、创建时间、启动时间、结束时间、E2E时长(min)、排队时长(min)、执行时长(min)。
- `runId` 以 `#` 前缀显示并可用 `htmlUrl` 打开；attempt 显示 `#attempt / 总重试 N 次`；`relatePr` 非空显示 `#PR 编号`，有链接时用 `relatePrUrl`；三个时长用 `formatFloat(value, { digits: 2, unit: ' min' })`；其他字段用 `formatValue`，空值为 `--`。
- 状态名称取 `workflowStatusMap[status] ?? status`；徽标 class 取 `workflowJobStatusMap[status]?.class ?? 'default'`。无 status 时不渲染徽标、直接显示空值。
- 所有后端驱动的 URL 走 `BaseLink` 的 `isSafeHttpUrl` 校验，仅 `http:`/`https:` 可点击，`target="_blank"` 固定 `rel="noopener noreferrer"`；文本空时回退 `EMPTY_VALUE`。
- `attempt === null` 且非 loading 时显示「暂无 attempt 信息」；此时抽屉底部 Job 列表仍保留。`params` 变更立即重新查摘要并触发新的 Job 查询。

### 7. 类型与接口

- 新增 `GithubScatterMetric`、`GithubScatterParams`、`GithubScatterPoint`、`GithubScatterResp`、`GithubWorkflowAttemptParams`、`GithubWorkflowAttemptData`；`GithubScatterPoint.runAttempt`、`retryCount`、各时长和 `status` 均按接口可为 `null`。`GithubWorkflowAttemptData` 的 `htmlUrl`、`createdAt`、`status` 和三项时长为可空类型，`startedAt`、`endedAt`、`relatePr`、`relatePrUrl` 为字符串；不要把筛选参数当成必定有值。
- `src/api/dashboard/github.ts`：`getGithubScatter(data: GithubScatterParams)` 以 `http.post(`${baseURL}/ops/github/scatter`, data)` 调用，返回 `Promise<ResultData<GithubScatterResp>>`；`getGithubWorkflowAttempt(params: GithubWorkflowAttemptParams)` 以 `http.get(`${baseURL}/ops/github/workflow-attempt?${qs.stringify(params)}`)` 调用，返回 `Promise<ResultData<GithubWorkflowAttemptData | null>>`；`baseURL = apiConfig.ops`。
- 接口沿用的既有能力：`getGithubChart`、`getWorkflowRunList`、`fetchWorkflowList`、`getCommonDetail` 不变；Job 表继续用 `getCommonDetail` 的 `github-workflow-job` 分类。本需求没有后端或数据库变更。

### 8. 可访问性、样式与共享

- tooltip 动态内容（Workflow 名称、运行日期、状态等）经 `escapeHtml`；颜色仅来自固定白名单或 ECharts 系列颜色，不拼接用户输入。
- `.chart-item` 通用悬浮效果放在 `src/views/dashboard/style.less`，由实际使用它的 `metric-chart.vue` 和 `github-scatter-chart.vue` 在各自 scoped `<style lang="less">` 中以相对路径引入，不做全局引入。
- 散点卡片高度 540px；空态覆盖层和 loading 都覆盖图表区域，不挤压筛选器；`append-to-body` 避免抽屉被卡片 `transform` 影响定位与层叠。
- `GithubChart` 只保留必要的 import/模板接入与 `refresh`，不把 scatter 的业务状态放到父级；`metric-chart.vue` 只补共享样式引入，无行为变更。

## 文件清单

| 文件                                                                              | 操作 | 说明                                                             |
| --------------------------------------------------------------------------------- | ---- | ---------------------------------------------------------------- |
| `src/types/github.ts`                                                             | 修改 | 新增散点与 Attempt 类型，补全 Job 可空链接                       |
| `src/api/dashboard/github.ts`                                                     | 修改 | 新增 scatter、workflow-attempt 接口封装                          |
| `src/components/base-link.vue`                                                    | 修改 | 支持可空 href/text 与安全 URL 降级                               |
| `src/views/dashboard/components/metric-chart.vue`                                 | 修改 | 按需引入共享 `.chart-item` 样式                                  |
| `src/views/dashboard/style.less`                                                  | 新增 | 共享 `.chart-item` 样式                                          |
| `src/views/dashboard/github/components/github-chart.vue`                          | 修改 | 嵌入散点图、选择上限与 refresh 联动                              |
| `src/views/dashboard/github/components/github-scatter-chart.vue`                  | 新增 | 散点卡片、请求、缩放、空态、点击抽屉                             |
| `src/views/dashboard/github/components/workflow-attempt-drawer.vue`               | 新增 | Attempt 摘要与 Job 分页抽屉                                      |
| `src/views/dashboard/github/scatter-utils.ts`                                     | 新增 | 散点纯函数与 ECharts option                                      |
| `src/views/dashboard/github/config.ts`                                            | 修改 | Job 列与固定左列宽度配置                                         |
| `src/api/dashboard/__tests__/github.test.ts`                                      | 修改 | 新接口参数测试                                                   |
| `src/views/dashboard/github/__tests__/scatter-utils.test.ts`                      | 新增 | 分组、缩放、tooltip 单测                                         |
| `src/views/dashboard/github/components/__tests__/github-chart.test.ts`            | 修改 | 选择上限和 refresh 联动测试                                      |
| `src/views/dashboard/github/components/__tests__/github-scatter-chart.test.ts`    | 新增 | 组件门控、重绘、点击、刷新测试                                   |
| `src/views/dashboard/github/components/__tests__/workflow-attempt-drawer.test.ts` | 新增 | 摘要、空态、并发、安全链接测试                                   |
| `src/views/dashboard/github/github-dashboard.vue`                                 | 集成 | 阈值配置成功调用 `chartRef.refresh()` 与 `jobTableRef.refresh()` |
| `src/views/dashboard/github/__tests__/github-dashboard.test.ts`                   | 集成 | 配置成功触发刷新测试                                             |

## 状态与边界

- 筛选切换期间旧请求未返回不会覆盖新结果；`requestSeq` 同时用于防止先发后至。渲染用 `renderSeq`，防止 ECharts 初始化等待期间再次切换指标导致旧 option 覆盖新图表。
- 指标切换只重算 option；`watch([points, metricType], renderChart)` 会重新渲染当前数据，点击事件在每次渲染后先 `off` 再 `on`，不会叠加回调。
- `truncated` 是完全由后端决定的展示提示，不在前端重新计数或裁剪。空态只在有 Workflow 选择时出现，避免未选筛选条件时误报“无数据”。
- `workflowName` 没有返回时，摘要标题用散点携带的名称；底部 Job 表仍按 `runId`/`runAttempt` 查询，不依赖标题。
- 安全边界：工具提示不使用 `v-html`，所有拼接 HTML 的动态值逐个 `escapeHtml`；Job、PR、运行详情链接都通过 `isSafeHttpUrl`；不从 URL 或后端取颜色。
- 已知取舍：`repoIds=undefined` 在前端不被视为“未选仓库”的硬门控，实际由父级清空选择保证；如果复用散点组件到其他页面，需要由调用方保证筛选门控，或补齐接口约定。
- 未改后端。本仓库不包含接口对应的服务端实现；后端分页、截断与 SQL 字段口径不在本次前端改动范围。
- 遗留事项：未执行 Phase 5 `archive.md` 归档（需用户明确触发）。

## 验证

- 相关 Vitest 测试通过，`npm run type-check` 通过。
- 模块验证覆盖：纯函数（分组、时间轴、缩放配置、转义、空值）、组件（请求门控、刷新并发、点击抽屉、截断、显示空态）、摘要（字段、状态、标题 fallback、URL 安全、竞态、Job 参数）、`github-chart` refresh 与 `github-dashboard` 配置成功刷新。
