# 工程安全运营看板三页签改造 — 实现任务

> 当前阶段：按《接口文档-安全合规看板业界对标》调整已有实现。
> 权威设计见 [design.md](./design.md)，本文只负责拆解到可执行粒度。
> 分支 `feat-engineering-security-tabs` 已有三页签骨架（旧契约），本轮按新契约调整，不重写整页。

## 0. 前置约定

- 目标仓：`openlibing-ops-web`，分支：`feat-engineering-security-tabs`（Windows 下分支名禁止使用 `/`）。
- 代码中不写注释；样式复用项目既有 `base-card` / `base-table` / `base-tabs` / `line-tabs`。
- 验证命令（在 `openlibing-ops-web` 下执行）：
  - 类型：`npm run type-check`
  - 单测：`npx vitest run src/views/dashboard/engineering-security/__tests__`
- `mock/**` 已被 `.gitignore` 忽略，任何 mock 文件不得进入提交。
- `vite.config.ts` 的本地代理/调试改动不属于本需求，不得纳入提交。

## 1. 依赖关系

```text
Task 1 (types/api)
   └── Task 2 (benchmark/columns config)
         ├── Task 4 (page-shell/score-tab-header)
         ├── Task 5 (score-dashboard-panel)
         ├── Task 7 (industry panel)
         └── Task 8 (compare panel)
Task 3 (echarts 注册，已完成)
Task 6 (view：metricConf + date 下发) ── 依赖 Task 4
Task 9 (repo-list 分页) ── 依赖 Task 1
Task 10 (mock) ── 可与 Task 5/7/8 并行
Task 11 (单测/类型检查) ── 依赖 Task 1/2/9
Task 12 (自测/提交) ── 依赖全部
```

## 2. 任务详情

### Task 1 — 类型与接口契约调整

**目标**：把 design.md 第 5 节契约固化为 TS 类型与请求函数。

**涉及文件**

- `src/types/engineering-security.ts`
- `src/api/dashboard/engineering-security.ts`

**实现要点**

1. 新增 `SecurityIndustryCompare`：仅 `benchmarkName`、`benchmarkScore`、`benchmarkMetrics`（按接口文档第 5 节），指标单元统一用 `SecurityMatrixMetric`。
2. `SecurityCommunityItem`、`SecurityProjectItem` 增加 `compare?: SecurityIndustryCompare | null`。
3. 重定义 `SecurityIndustryItem`：`name`、`subjectType`、`matchName`、`isBaseline`、`score`、`metrics`；新增 `SecurityIndustryData { benchmarks: SecurityIndustryItem[] }`。
4. 新增 `SecurityRadarSeries { name, score, nodeCount, metrics }` 与 `SecurityCompareRadarData { baseline, projectAvg, benchmarkAvg }`（`compare-radar` 响应）。
5. 删除 `SecurityBenchmarkMetric`、`SecurityCompareBenchmarkItem`、`SecurityCompareProjectItem`、`SecurityCompareData`。
6. `SecurityRepoMatrixParams` 增加 `page`、`pageSize`、`sortField`（`scoreRule`/`scoreAll`）、`sortRule`（`asc`/`desc`）。
7. API：新增具名参数类型 `SecurityIndustryDataParams`（`startDate?`、`onlyBaseline?`）、`SecurityCompareRadarParams`（`startDate?`），`getEngineeringSecurityIndustryData(params: SecurityIndustryDataParams)` 返回 `SecurityIndustryData`；`getEngineeringSecurityCompareRadar(params: SecurityCompareRadarParams)` 返回 `SecurityCompareRadarData`；`getEngineeringSecurityRepoMatrix` 返回 `PagerData<SecurityRepoMatrixItem>`；删除 `getEngineeringSecurityCompareData`。

**完成标准**

- [ ] 类型无 `any`，新契约字段齐全。
- [ ] 无残留 `compare-data` 引用。
- [ ] `npm run type-check` 通过。

---

### Task 2 — `config/benchmark.ts` 与 `config/columns.ts`

**目标**：收敛分数工具、表头 `subLabel` 与列构建。

**涉及文件**

- `src/views/dashboard/engineering-security/config/benchmark.ts`
- `src/views/dashboard/engineering-security/config/columns.ts`

**实现要点**

1. 删除 `getCompareScoreClass`：对比表指标单元格改用 `metric-cell`，颜色只取后端 `light`。
2. 删除无引用的 `toMetricScoreMap`。
3. 新增 `buildBaselineSubLabelMap(metrics)`：入参为评分看板自行请求的基准线 `metrics`，生成 `metricCode → 标杆 {score}`，缺失为 `标杆 NA`；简化为 `new Map(...)` 写法。
4. `buildSecurityMetricColumns(metricConf, subLabelMap?)`：叶子列挂 `subLabel`。
5. `buildSecurityIndustryColumns`：`name`、`score`、指标列；删除旧 `projectName/totalScore`。
6. 移除 `SECURITY_BENCHMARK_EXCLUDED_COMMUNITY` 等静态对标假设；标杆名改为取 `industry-data` 中 `isBaseline=1` 行的 `name`。
7. `formatBenchmarkScore` 空值统一引用 `light-status` 导出的 `EMPTY_SECURITY_TEXT`（`NA`），其余 `String(score)`，不处理小数位、不判断负数；删除未使用的 `formatCompareScore`。
8. 差值 `getScoreDiffMeta` 先 `toFixed(2)` 归一化再比较，避免浮点残差出现 `+0.00/-0.00`；持平用中性色 `text-slate-600`，正绿负红。
9. 三处重复的指标列定义抽取为 `buildMetricLeafColumns(metrics)`，供评分看板、业界数据、对比分析复用。

**完成标准**

- [ ] 工具函数均为纯函数。
- [ ] 指标列顺序 = `metricConf` 顺序。
- [ ] `npm run type-check` 通过。

---

### Task 3 — 雷达图注册

**目标**：`src/plugins/charts/echarts.ts` 注册 `RadarChart` + `RadarComponent`。

**状态**：已完成。

**完成标准**

- [x] 雷达图可渲染，无“组件未注册”告警。

---

### Task 4 — 顶栏日期上提与评分看板子头部

**目标**：日期从评分看板内部上提到 `page-shell`，三页签共享；子头部只留面包屑。

**涉及文件**

- `src/views/dashboard/engineering-security/components/page-shell.vue`
- `src/views/dashboard/engineering-security/components/score-tab-header.vue`

**实现要点**

1. `page-shell.vue`：品牌 + `line-tabs` + 右侧 `el-date-picker`（`value-format="YYYY-MM-DD"`、`clearable=false`、禁用未来日期）；新增 `defineModel date`，对外只暴露 `tab`、`date`。
2. `score-tab-header.vue`：移除日期，仅保留面包屑；props `crumbs`、emit `crumb-click`。
3. 日期默认值为昨天，由 `engineering-security-view.vue` 初始化。

**完成标准**

- [ ] 三页签顶部日期一致。
- [ ] 评分看板子头部只剩面包屑。
- [ ] `npm run type-check` 通过。

---

### Task 5 — 评分看板行内 `compare` 展示

**目标**：用 `/common/detail` 行内 `compare` 替换 `compare-data` 方案；开关仅控制展示。

**涉及文件**

- `src/views/dashboard/engineering-security/components/score-dashboard-panel.vue`
- `src/views/dashboard/engineering-security/components/metric-cell.vue`

**实现要点**

1. 删除 `compareData`、`compareLoading`、`compareError`、`benchmarkProjectMap`、`benchmarkNameMap` 与 `getEngineeringSecurityCompareData` 调用。
2. 行数据保留 `compare`；面板自行请求基准线（`onlyBaseline: true`，`startDate=date`，初始挂载与日期变化时请求），`baselineSubLabelMap` 取基准线 `metrics`，传入 `buildSecurityMetricColumns`。
3. `showIndustry` 仅控制展示：为真时展示「对标项目」列、指标列传 `benchmarkMetric = row.compare?.benchmarkMetrics` 同 `metricCode` 分数；为假时与现状一致。
4. 「对标项目」列展示 `项目名 (分数)`；`compare?.benchmarkName` 为空显示 `--`（名称类空值），有对标但 `benchmarkScore` 为空显示 `(NA)`（分数类空值）。
5. `metric-cell.vue` 当前值与对标值均交给 `getSecurityMatrixCellMeta`，颜色只取各自 `light`（1 绿 / 2 黄 / 3 红）；无 `light` 灰色，不做差值判断或阈值兜底。
6. 基准线触发时机：`watch(() => props.date, ..., { immediate: true })`，初始挂载与日期变化时请求，与开关状态无关。`watch(date)` 立即重拉社区汇总并记录 `lastFetchedDate`；`onActivated` 时若 `date` 与 `lastFetchedDate` 不一致则补拉。

**完成标准**

- [ ] 开关打开后表头显示 `标杆 {score}`、出现「对标项目」列（`项目名 (分数)`）、单元格显示 `当前值 / 对标值`。
- [ ] 单元格颜色只取后端 `light`，当前值与对标值各自着色，无前端兜底。
- [ ] 开关切换不触发基准线请求。
- [ ] `npm run type-check` 通过。

---

### Task 6 — view 只传 `metricConf` 与 `date`

**涉及文件**

- `src/views/dashboard/engineering-security/engineering-security-view.vue`

**实现要点**

1. `date = ref(昨天)`，通过 `v-model:date` 传给 `page-shell`。
2. `activeComponent = TAB_PANELS[activeTab]`；模板直接给三个面板传 `:metric-conf="metricConf" :date="date"`，入口不做 `panelProps` 分支、不传 `baseline`。
3. 入口不请求任何业务数据（基准线由评分看板自行请求），只负责加载 `metricConf` 与维护共享 `date`。
4. 保持 `keep-alive` 与懒挂载，`<component :is="activeComponent" :key="activeTab" :metric-conf="metricConf" :date="date" />`。

**完成标准**

- [ ] 切页签不重置日期。
- [ ] 基准线由评分看板自行请求（初始挂载与日期变化，与开关无关），入口不请求业务数据、不下发 `baseline`。
- [ ] `npm run type-check` 通过。

---

### Task 7 — 业界数据面板

**涉及文件**

- `src/views/dashboard/engineering-security/components/industry-data-panel.vue`

**实现要点**

1. props：`metricConf`、`date`。
2. `getEngineeringSecurityIndustryData({ startDate: date })`，取 `res.data.benchmarks`。
3. 行：按接口返回顺序直接映射（首条即 `isBaseline===1` 基准线），前端不重排；`metricMap = toSecurityMetricMap(item.metrics)`。
4. 列使用新 `buildSecurityIndustryColumns`；`name` 插槽对 `isBaseline===1` 加「业界标杆」标签与加粗；指标列复用 `metric-cell`，颜色只取后端 `light`。
5. 头部「标杆项目」按 `isBaseline===1` 取 `name`（不依赖 `rows[0]`），缺失显示 `--`。
6. `onMounted` 首次请求；`watch(date)` 变化即重拉；业界数据面板只在初始挂载与日期变化时请求，不区分激活状态，不做 `onActivated` 补拉；`loadData` 维护 `loadSeq`，响应返回后校验序号，过期响应丢弃。

**完成标准**

- [ ] 单表格不分页，首行为标杆并带标签。
- [ ] `npm run type-check` 通过。

---

### Task 8 — 对比分析面板

**涉及文件**

- `src/views/dashboard/engineering-security/components/compare-analysis-panel.vue`
- 复用 `radar-compare-chart.vue`、`config/columns.ts`

**实现要点**

1. props：`metricConf`、`date`；`visible` 由 `onActivated/onDeactivated` 维护，雷达 `v-if="visible"`。
2. 取数：并行请求 `getCommonDetail`（`security-community-summary`，`includeMetrics=true`，`startDate=date`）、对 `hasSubCommunity===1` 的社区并行拉 `security-project-list`、以及 `getEngineeringSecurityCompareRadar({ startDate: date })`；前两者合并为行集合，行内 `compare` 原样保留，不按 `compare` 过滤。
3. 汇总雷达一「全部项目 vs 业界标杆」：`compare-radar` 的 `projectAvg` + `baseline`（图例 `项目平均` / 基准项目名）；汇总雷达二「全部项目 vs 对标项目」：`compare-radar` 的 `projectAvg` + `benchmarkAvg`（图例 `项目平均` / `对标项目平均`，红色参照线 `#ef4444`）。
4. 表一「全项目 vs 对标项目」：只保留 `benchmarkName` 非空的行；表二「全项目 vs 业界标杆」：全部行，参照取自 `compare-radar` 的 `baseline.metrics` 与 `baseline.score`；两表指标单元格复用 `metric-cell`（`show-industry`），两值各按后端 `light` 着色。
5. 行点击：内联「单项目下钻对比」卡片并排两张雷达 —— `项目 vs 对标项目`（该行 `metrics` vs `compare.benchmarkMetrics`，红色）与 `项目 vs 业界标杆`（该行 `metrics` vs `compare-radar.baseline.metrics`，绿色）；无对标项目的行只展示 vs 业界标杆一张；保持两张雷达，不采纳接口文档第 9 节单雷达回退建议；首次点击滚动到卡片；不展示指标得分明细表。
6. `watch(date)` 立即重新取数并记录 `lastFetchedDate`；`onActivated` 时若 `date` 与 `lastFetchedDate` 不一致则补拉；`compare-radar` 失败时两张雷达为空，失败/空数据占位。请求序号 `loadSeq` 需在 `Promise.all`（社区汇总 + 各社区子项目）返回后、写入 `rows/treeReady/loading` 之前再次校验。

**完成标准**

- [ ] 两张汇总雷达（vs 业界标杆 / vs 对标项目，均取 `compare-radar`）、两张表、单项目下钻两张雷达均正常。
- [ ] 行数据不因 `compare` 为空被过滤；对比表一只保留 `benchmarkName` 非空的行。
- [ ] 无对标项目的行只展示「vs 业界标杆」一张图；`compare-radar` 失败时仅两张雷达为空、明细表仍展示。
- [ ] `npm run type-check` 通过。

---

### Task 9 — 仓库列表分页

**涉及文件**

- `src/views/dashboard/engineering-security/components/repo-list.vue`

**实现要点**

1. 移除 `:pager-show="false"`，启用 `base-table` 分页器（`pageSizes [10,20,50,100]`），默认 `pageSize=20`。
2. `handleTableData` 读取 `ResultData<PagerData<SecurityRepoMatrixItem>>` 的 `records/total`。
3. `scoreRule`/`scoreAll` 已 `sortable`，由 `base-table` 传 `sortField`/`sortRule`，移除本地排序。

**完成标准**

- [ ] 翻页请求带 `page/pageSize`，总数正确。
- [ ] 排序请求带 `sortField/sortRule`。
- [ ] `npm run type-check` 通过。

---

### Task 10 — 本地 mock（不提交）

**涉及文件**

- `mock/engineering-security.mock.ts`

**实现要点**

1. `POST /gateway/openlibing-ops/security/industry-data` 返回 `{ benchmarks: IndustryItem[] }`，覆盖 `isBaseline=1`、`matchName` 为 `null`、`score=null`。
2. 删除 `compare-data` mock。
3. 在 `common/detail` mock 中补充行内 `compare` 示例，覆盖 `compare=null` 与 `benchmarkName` 为空的两种无对标场景。
4. 不执行 `git add mock/`。

**完成标准**

- [ ] `git status` 不出现 mock 文件。
- [ ] 三页签本地可展示数据与占位。

---

### Task 11 — 单测与类型检查

**涉及文件**

- `src/views/dashboard/engineering-security/__tests__/`：`light-status.test.ts`、`benchmark-config.test.ts`、`compare-analysis-panel.test.ts`、`score-dashboard-panel.test.ts`、`industry-data-panel.test.ts`、`radar-compare-chart.test.ts`、`page-shell.test.ts`、`small-components.test.ts`

**实现要点**

1. 移除 `getCompareScoreClass` 用例（对比表已改用 `metric-cell`）。
2. 分数格式化：分数类空值→`NA`、名称类空值→`--`、非空原样输出（不处理小数位与负数）；差值覆盖正/负/持平与浮点残差。
3. `buildBaselineSubLabelMap` 用例（有分/缺分）。
4. `buildSecurityIndustryColumns` 列顺序改为 `name/score/...metricCodes`。
5. 面板级挂载用例：三个面板取数、空/失败占位、过期响应丢弃（手动待决 Promise 制造真乱序）、`isBaseline` 定位标杆。
6. 运行全部单测（9 文件 65 例）与 `npm run type-check`。

**完成标准**

- [ ] 单测全部通过。
- [ ] `npm run type-check` 通过。

---

### Task 12 — 自测与提交

**自测清单**

- [ ] 三页签切换与缓存正常。
- [ ] 顶部日期对三页签一致生效；修改日期后当前页签重新取数，切回其他已缓存页签按新日期补拉；业界数据面板只在初始挂载与日期变化时请求。
- [ ] 评分看板开关打开：表头 `标杆 {score}`、对标项目列 `项目名 (分数)`、`当前值 / 对标值`，两值各按后端 `light` 着色。
- [ ] `compare=null` 行按无对标处理，显示 `--` 且不加对标值、不着色。
- [ ] 业界数据：首行为标杆 + 「业界标杆」标签、无派生列。
- [ ] 对比分析：并行请求社区汇总、子项目与 `compare-radar`；两张汇总雷达（vs 业界标杆 / vs 对标项目）的均值曲线与基准线取自 `compare-radar`；两张表、单项目下钻两张雷达；无对标项目只展示 vs 业界标杆一张；「全项目 vs 对标项目」表只含 `benchmarkName` 非空的行。
- [ ] 仓库列表：翻页与 `scoreRule/scoreAll` 后端排序正确。
- [ ] 指标为空、缺分、接口失败、`compare-radar` 失败（雷达空但明细表在）占位正确。
- [ ] 窄屏表格内部横向滚动，无页面溢出。

**提交**

- 单 commit，`feat(engineering-security): ...`，body 说明按新接口契约调整；trailers 按 AGENTS.md 补 `Co-authored-by` 与 `Generated-by`。
- 不创建 PR，先交用户自测；用户确认后再走 PR 流程。

**完成标准**

- [ ] 自测清单通过。
- [ ] commit 已提交，工作区无 leftover（mock 除外）。
