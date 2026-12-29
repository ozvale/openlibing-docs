# github-job-dimension — 技术设计

## 方案

新增页面级 `github-job-table.vue`，与既有 `github-table.vue` 分离，避免改变 Workflow 主表的列设置、导出和下钻逻辑。`github-dashboard.vue` 在原有汇总表之后挂载新表，并将同一个 `subParams` 传入；新组件仅读取日期、代码仓与状态字段。阈值配置成功后，看板统一触发图表与 Job 汇总表刷新。

## 表格与请求

- 复用 `base-table`、`base-column` 和 `getCommonDetail`，不新增 API 函数。
- 固定 `category='github-job-dimension'`，`stop-key='repoIds'`，沿用组件分页、筛选、排序、加载和空态机制。
- 顶部仅继承 `startDate/endDate/repoIds/status`，不串入顶部 `workflowNameLike/workflowNames`；顶部条件变化后回到第 1 页。默认 `page=1&pageSize=10`，可切换每页 20/50/100 条。
- 配置既有 `spanList=['repoName','workflowName']`，合并当前页内连续相同的代码仓和 Workflow 单元格；通用 `getSpanData` 按 `spanList` 顺序校验所有父列值，Workflow 合并不跨代码仓，后续列合并不跨上层分组。
- 新增 `githubJobDimensionColumns`：代码仓、Workflow 名称、Job 名称、运行次数、Job 排队时长 P50/P90/P95、Job 执行时长 P50/P90/P95。
- Workflow 名称插槽在 `minDurationSeconds` 有值时展示 `≥Ns 计入` 标签，不新增独立阈值列。
- Workflow 名称列设置 `filterKey='workflowNameLike'` 和输入筛选；Job 名称列设置 `filterKey='jobNameLike'`、输入筛选和最大 200 字符，两者独立生效。
- 代码仓、Workflow 名称和 Job 名称不设置 `sortable`，运行次数与时长指标排序字段只使用接口白名单。
- 代码仓列沿用安全外链策略，仅 `http/https` 渲染链接，其他值显示纯文本，新窗口带 `noopener noreferrer`。
- 指标使用通用 `formatValue`，不做秒转分钟或前端聚合；`jobRunCount=null` 与时长空值均显示 `--`。

## 精确下钻

- `GithubJobDetailParams` 增加可选 `jobName`、`jobNameExact` 字段，旧调用不传时行为不变。
- 新表点击大于 0 的 `jobRunCount` 后，将当前行的 `repoId/repoName/workflowName/jobName` 与页面日期、状态写入 `detailParams`，并固定 `jobNameExact=true`。
- `job-detail-dialog.vue` 将新增字段透传进 `github-job-stat` 查询；精确 Job 下钻时关闭明细表 Job 名称筛选，其他下钻沿用原列配置、状态筛选和分页。
- 运行次数使用 Element Plus link button，保证键盘可操作；0 显示为不可点击文本，空值显示 `--`。

## 阈值配置后的联动刷新

- `github-job-table.vue` 通过 `defineExpose({ refresh })` 调用 `base-table` 的 `getTableData()`，复用当前筛选、排序和分页状态。
- `github-dashboard.vue` 的 `handleConfigSuccess` 同时调用图表和 Job 汇总表的 `refresh`。
- `github-chart.vue` 刷新 Workflow 选项后，如果选择未变化则显式调用散点图 `refresh`；选择已变化时沿用既有选择监听加载散点数据，避免重复请求。
- `github-scatter-chart.vue` 暴露 `loadScatter` 为 `refresh`，支持筛选不变时重新请求散点数据。

## 类型

新增 `GithubJobDimensionRow`，字段与接口一致：`repoId/repoName/repoUrl/workflowName/minDurationSeconds/jobName/jobRunCount/queueP50/queueP90/queueP95/execP50/execP90/execP95`。其中 `minDurationSeconds`、`jobRunCount` 和时长字段允许 `null`。不为通用分页响应增加重复类型。

## 涉及文件

| 文件                                                                           | 操作 | 说明                                   |
| ------------------------------------------------------------------------------ | ---- | -------------------------------------- |
| `src/views/dashboard/github/components/github-job-table.vue`                   | 新增 | Job 汇总表及精确下钻入口               |
| `src/views/dashboard/github/github-dashboard.vue`                              | 修改 | 挂载新表、复用顶部筛选并联动配置后刷新 |
| `src/views/dashboard/github/config.ts`                                         | 修改 | 新增 Job 汇总列配置                    |
| `src/views/dashboard/github/components/github-table.vue`                       | 修改 | 原表标题明确为代码仓 Workflow 指标汇总 |
| `src/views/dashboard/github/components/github-chart.vue`                       | 修改 | 配置成功后按选择状态联动散点图刷新     |
| `src/views/dashboard/github/components/github-scatter-chart.vue`               | 修改 | 暴露散点数据刷新方法                   |
| `src/views/dashboard/github/components/job-detail-dialog.vue`                  | 修改 | 透传 Job 精确筛选参数                  |
| `src/types/github.ts`                                                          | 修改 | 新增行类型并扩展下钻参数               |
| `src/utils/get-span-data.ts`                                                   | 修改 | 按父列约束层级行合并范围               |
| `src/views/dashboard/github/components/__tests__/github-job-table.test.ts`     | 新增 | 请求、筛选、层级合并、阈值与下钻测试   |
| `src/views/dashboard/github/components/__tests__/job-detail-dialog.test.ts`    | 新增 | 新旧下钻参数兼容测试                   |
| `src/views/dashboard/github/__tests__/github-dashboard.test.ts`                | 修改 | 验证新表挂载、筛选及配置后刷新联动     |
| `src/views/dashboard/github/components/__tests__/github-chart.test.ts`         | 修改 | 验证选择不变时散点图仍会刷新           |
| `src/views/dashboard/github/components/__tests__/github-scatter-chart.test.ts` | 新增 | 验证散点数据主动刷新                   |

## 验证

- TDD：先新增失败测试，确认失败原因是组件或参数尚未实现，再进入实现。
- 运行 GitHub 看板相关 Vitest，不运行无关全量测试。
- 执行 `npm run type-check` 与 `npm run build`。
- 自检无无关格式化、无业务仓 spec、无敏感信息、无新增 `any`、无代码注释。

## 风险

- 顶部筛选变化可能触发重复请求：完全复用 `base-table` 既有 watch/search 机制，不增加第二套请求监听。
- 新表与 Workflow 表顶部筛选串参：新表只解构约定字段；Workflow 列头筛选单独发送 `workflowNameLike`，测试分别验证两个名称筛选互不串参。
- 同名 Workflow 跨代码仓误合并：`getSpanData` 同时比较当前列与所有父列，并为跨代码仓、跨 Workflow 场景增加回归测试。
- 配置成功后散点图重复请求：仅在 Workflow 选择未变化时显式刷新；选择变化时复用既有监听。
- 旧下钻兼容性：新增参数均为可选，旧入口不传 `jobNameExact`，并增加回归测试。
