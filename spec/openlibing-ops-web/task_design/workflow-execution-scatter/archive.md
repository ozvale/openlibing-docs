# workflow-execution-scatter — 归档

## 关联

- 业务 Issue：<https://gitcode.com/openlibing/openlibing-ops/issues/433>（保持 open，本需求只覆盖其中 GitHub PR 门禁散点图与 Attempt 抽屉部分）
- 业务 PR：<https://gitcode.com/openlibing/openlibing-ops-web/merge_requests/273>（已合入 `main`，3 个 commit，15 个文件，+1082/-23）
- 后续集成 PR：<https://gitcode.com/openlibing/openlibing-ops-web/merge_requests/283>（阈值配置成功后的散点图与 Job 表刷新联动）
- docs PR：<https://gitcode.com/openlibing/openlibing-docs/merge_requests/1672>（待合入）

## 交付历程

- commit [`3696cd42b3cf17a355a09f738a930048d554f83b`](https://gitcode.com/openlibing/openlibing-ops-web/commit/3696cd42b3cf17a355a09f738a930048d554f83b)：`feat(github): add workflow scatter chart and attempt drawer`
- commit [`e9048113b97e5c3e762d7a723f580030ff78d340`](https://gitcode.com/openlibing/openlibing-ops-web/commit/e9048113b97e5c3e762d7a723f580030ff78d340)：`test(github): cover workflow scatter chart and attempt drawer`
- commit [`6ad863694d81c0b3768151abc7febb37642b81b1`](https://gitcode.com/openlibing/openlibing-ops-web/commit/6ad863694d81c0b3768151abc7febb37642b81b1)：`fix(github): address AI review comments on scatter chart`
- 后续 `main` 集成（`!283`）：
  - commit [`55caa9ea8cb8f496568d820ef717d2fd6030e733`](https://gitcode.com/openlibing/openlibing-ops-web/commit/55caa9ea8cb8f496568d820ef717d2fd6030e733)：阈值配置成功后刷新 Job 表（本需求关联部分）
  - commit [`38dcbe33a10d1784734288ecced77f9442204b0f`](https://gitcode.com/openlibing/openlibing-ops-web/commit/38dcbe33a10d1784734288ecced77f9442204b0f)：`fix(github): refresh scatter chart after threshold config success`

## 用户自测反馈

- 图表布局与交互：散点图底部留白、图例位置、X/Y 轴间距需要调整；Y 轴不能出现负刻度。后续按反馈支持双轴缩放，并移除滑块，只保留 `inside` 数据缩放。以上调整最终收敛到 `main` 的图表配置。
- 文案与数据口径：Tooltip 和摘要统一空值处理与数值格式，展示 `#运行ID`、`#attempt / 总重试 N 次`、`#attempt (总重试 N 次)` 等约定文本；重试次数直接取接口 `retryCount`，不按 `runAttempt - 1` 自行推算。
- 组件职责：移除 `github-chart.vue` 中额外的 `workflowOptionsReady` 状态和复杂门控，散点图直接使用 `workflowNames` 与现有筛选 watch；阈值配置成功后由父级协调趋势图和 Job 表刷新。
- 代码与测试清理：删除生产模板中的 `data-test` 属性、未使用类型字段、冗余包装节点、重复样式和无意义测试断言；清理无用导入、导出与辅助函数。
- 样式归属：`.chart-item` 从组件样式中抽离到模块 `style.less` 后，由实际使用它的 `metric-chart.vue`、`github-scatter-chart.vue` 在 scoped 样式中引入，不通过模块入口全局引入。
- 信息密度与排版：字号使用整数、偶数；抽屉摘要使用自适应网格，默认展示尽可能多的列；分页器左右和底部保留 16px 留白；抽屉头部精简为名称、标题及 `#runId · attempt #runAttempt` 副标题。

## 最终验证

- PR `!273` 合入前记录：`npx vitest run` 覆盖 API、散点纯函数、散点组件、趋势图与抽屉共 5 个文件 42 项通过；`npm run type-check` 通过。
- 后续集成提交为阈值配置成功后的散点图刷新补充了回归测试，并随 `!283` 合入 `main`。
- 交互与样式经过用户多轮反馈修正后合入。

## 设计偏差与取舍

- 本需求仅修改前端，后端接口、数据库和权限沿用既有能力；散点请求使用 `POST /ops/github/scatter`，Attempt 摘要使用 `GET /ops/github/workflow-attempt`，Job 列表复用 `getCommonDetail` 的 `github-workflow-job` 分类。
- 散点图复用父级筛选，不新增独立筛选器；保留 `WORKFLOW_SELECT_LIMIT = 50` 的父级截断与散点请求防御性截断。
- 缩放仅保留两个 `type: 'inside'` 的 dataZoom，不渲染滑块；X 轴使用 `startTime` 时间轴，Y 轴固定在 0 起点并设置数据边界留白。
- 未引入 `workflowOptionsReady`；刷新时父级先比较 `workflowSelected` 的 JSON，选择不变则显式调用散点图 `refresh()`，选择变化则依赖筛选 watch 自然重载。
- Job 列表不增加 attempt 列，也不额外推导继承 Job；只展示当前 Attempt 对应的分页 Job。

## 可复用经验

- ECharts 时间散点图的布局需要显式设置 `grid`、`legend`、`boundaryGap` 与坐标轴标签；调试缩放和裁切时优先用真实浏览器检查最终 option，而不是只依赖配置推断。
- 仅局部图表使用的共享样式放在模块 `style.less`，由实际使用组件在 scoped 样式中引入，不要把影响范围扩大到整个模块入口。
- Workflow 的 `runAttempt` 是当前 attempt 序号，`retryCount` 是整次 run 的总重试次数，两者不能互相替代；展示前先核对接口字段口径。
- 文档的验证描述应聚焦覆盖范围与结果，不写死会随 `main` 演进的测试数量；本地路径、分支名和提交元数据不写入需求/设计文档。

## 归档日期

2026-12-29
