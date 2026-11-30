# 工程安全运营看板三页签改造 — 技术设计

## 1. 方案概述

`engineering-security-view.vue` 增加 `activeTab` 与统一日期状态；「评分看板」「业界数据」「对比分析」为三个面板组件，首次访问时懒加载、之后保持挂载。

数据来源按最新接口文档：

- 评分看板与对比分析复用 `POST /common/detail`，对标数据随行内 `compare` 下发，不再单独请求 `security/compare-data`。
- `compare` 仅包含 `benchmarkName`、`benchmarkScore`、`benchmarkMetrics`；业界基准线不再随行下发。
- 评分看板基准线由 `score-dashboard-panel.vue` 自行通过 `POST /security/industry-data`（`onlyBaseline=true`、`startDate` 取当前快照日）请求，在组件初始挂载与 `date` 变化时触发，与 `showIndustry` 开关状态无关；入口不再请求或下发 `baseline`。
- 对比分析的两张汇总雷达改由 `POST /security/compare-radar` 后端聚合：`projectAvg` / `benchmarkAvg` / `baseline` 三条曲线直接取接口返回，前端不再用 `common/detail` 行数据求均值，也不接收 `baseline` prop。
- 业界数据使用新增 `POST /security/industry-data`。
- 代码仓矩阵 `POST /security/repo-matrix` 改为 `PageResult` 真分页。

## 2. 页面布局

### 2.1 全局顶栏（品牌 + 页签 + 日期）

- 顶栏一行：品牌 + 页签 + 右侧日期筛选，高度恒定，跨页签切换不跳动。
- 日期为三个页签共享的**快照日**：评分看板、业界数据、对比分析取数都使用该日期。
- 面包屑不属于全局导航，作为「评分看板」内部子头部，见 2.2。

```text
┌──────────────────────────────────────────────────────────────────────────────────┐
│ [icon] SecScore │ (评分看板) 业界数据  对比分析              日期 [2026-11-25]        │
└──────────────────────────────────────────────────────────────────────────────────┘
```

交互约定：

| 行为     | 说明                                                                                                                                     |
| -------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| 切换页签 | 仅切换内容区；已访问过的页签保持挂载，评分看板的 `view`（summary/repoList/repoDetail）、下钻上下文、开关状态与滚动位置全部保留           |
| 页签样式 | 复用 `line-tabs`（白底、选中蓝字加粗 + 底部 2px 下划线），与 `base-tabs` 共用 `useTabsIndicator`；`base-tabs` 保持不变，其他页面不受影响 |
| 日期筛选 | 位于顶栏右侧，三个页签共享；默认昨天，禁用未来日期；变化后当前页签重新取数                                                               |
| 面包屑   | 位于评分看板子头部左侧，仅评分看板且 `crumbs.length > 1` 时显示，点击行为不变                                                            |

### 2.2 评分看板（含子头部）

- 子头部只承载面包屑（左），属于评分看板的一部分，在评分看板滚动区域内 `sticky top-0 z-30` 吸顶。
- 下钻到仓库列表/明细时，子头部保持不动（仅面包屑更新），下方内容区独立滚动。
- 「社区/项目全指标矩阵」卡片标题栏右侧保留「显示业界数据」开关（`el-switch`，默认关闭）：
  - 关闭：指标列保持现有展示（仅当前分值），不展示「对标项目」列。
  - 打开：指标列表头第二行展示 `标杆 {score}`（取评分看板自行请求的基准线 `metrics` 同 `metricCode` 分数；缺失显示 `标杆 NA`）；每行指标列展示 `当前分值 / 对标分值`；新增「对标项目」列展示该行 `compare.benchmarkName`，有对标时格式为 `项目名 (分数)`（分数缺失显示 `(NA)`），无对标只显示 `--`。
  - 对标分取该行 `compare.benchmarkMetrics` 中同 `metricCode` 的分数；`compare` 为 `null` 时该行无对标。
  - 单元格颜色只取后端 `light`：当前值与对标值各自按自己的 `light` 着色（1 绿 / 2 黄 / 3 红），不做前端差值判断或分数阈值兜底；分数类空值（`status=null`、无指标、有 `status` 但 `score` 为空、`na`）统一显示 `NA`、`deferred` 显示「暂缓」；名称类空值显示 `--`。
  - 对标数据随 `/common/detail` 一起返回，对标数据本身不额外请求；开关仅控制展示，基准线由面板在初始挂载与日期变化时请求；`compare=null` 时按无对标处理。

```text
┌ 评分看板 ──────────────────────────────────────────────────────────────────────────┐
│ 社区汇总 › CANN › repo-a                                                             │ ← 子头部（吸顶）
├────────────────────────────────────────────────────────────────────────────────────┤
│ ┌ base-card ─────────────────────────────────────────────────────────────────────┐ │
│ │ 社区/项目全指标矩阵                        显示业界数据 [ ○ ]                  │ │
│ │ ┌────────────────────────────────────────────────────────────────────────────┐ │ │
│ │ │ 社区名称 │ 对标项目    │ 全部得分 │ 规则项总分 │ 开源许可证 │ … │ 已知漏洞     │ │ │
│ │ │          │             │          │            │ 标杆 9.6   │ … │ 标杆 9.0     │ │ │
│ │ │ Ascend ▾ │ -           │ 9.20     │ 9.10       │ 10 / 9.6   │ … │ 9 / 9.0      │ │ │
│ │ │ CANN     │ nccl (9.7)  │ 9.10     │ 9.00       │ 10 / 9.6   │ … │ 8 / 9.0      │ │ │
│ │ └────────────────────────────────────────────────────────────────────────────┘ │ │
│ │ 共 N 个社区 · 仓库合计 M                                                         │ │
│ └────────────────────────────────────────────────────────────────────────────────┘ │
└────────────────────────────────────────────────────────────────────────────────────┘
```

### 2.3 业界数据页签

单卡片占满内容区高度，表头固定、项目列左固定、横向滚动，不分页。

```text
┌ base-card（h-full，flex column）──────────────────────────────────────────────────────────┐
│ 业界标杆数据（只读）                           标杆项目：fluxcd/flux2                       │
├───────────────────────────────────────────────────────────────────────────────────────────┤
│ 项目（左固定）      │ 总分 │ 开源许可证 │ 版权合规 │ … │ 已知漏洞   │
│ fluxcd/flux2 [业界标杆] │ 9.6  │ 10         │ 10       │ … │ 5          │
│ nccl                │ 9.7  │ 10         │ 10       │ … │ 6          │
│ pytorch/pytorch     │ 9.4  │ 10         │ 10       │ … │ 5          │
│ …                   │ …    │ …          │ …        │ … │ …          │
└───────────────────────────────────────────────────────────────────────────────────────────┘
```

规则：

- 行顺序：后端返回 `isBaseline=1` 的业界标杆行为首条，其余按接口顺序，前端不重排；标杆行按 `isBaseline===1` 定位（表头「标杆项目」同样按该字段取 `name`），不依赖数组下标。
- 标杆行：浅蓝底色 + 「业界标杆」标签；项目名加粗。
- 指标列：由 `metricConf` 顺序平铺生成，不生成分组表头；不包含「漏洞响应率」等派生列。
- 不展示「对标项目（ops 侧）」列。
- 表格区域占满卡片剩余高度（`base-table height="100%"`），纵向滚动在表格内部。

### 2.4 对比分析页签

内容区纵向滚动，四个区块自上而下排列；单项目雷达卡片默认隐藏。

```text
┌ base-card 汇总对比 ───────────────────────────────────────────────────────────────────────┐
│ 汇总对比                                                                                   │
│ ┌───────────────────────────────────────┐ ┌───────────────────────────────────────┐      │
│ │        全部项目 vs 业界标杆             │ │        全部项目 vs 对标项目            │      │
│ │                ╱╲                     │ │                ╱╲                     │      │
│ │  ● 项目平均   ● fluxcd/flux2           │ │  ● 项目平均   ● 对标项目平均            │      │
│ └───────────────────────────────────────┘ └───────────────────────────────────────┘      │
└────────────────────────────────────────────────────────────────────────────────────────────┘
┌ base-card 全项目 vs 对标项目 ──────────────────────────────────────────────────────────────┐
│ 全项目 vs 对标项目                                                                         │
│ ┌────────────────────────────────────────────────────────────────────────────────────────┐ │
│ │ 项目（左固定） │ 总分 │ 对标项目 │ 对标总分 │ 差值  │ 开源许可证 │ … │ 已知漏洞          │ │
│ │ CANN           │ 9.1  │ nccl     │ 9.7      │ -0.60 │ 10 / 10    │ … │ 8 / 9             │ │
│ └────────────────────────────────────────────────────────────────────────────────────────┘ │
└────────────────────────────────────────────────────────────────────────────────────────────┘
┌ base-card 全项目 vs 业界标杆 ──────────────────────────────────────────────────────────────┐
│ 全项目 vs 业界标杆                                                                         │
│ ┌────────────────────────────────────────────────────────────────────────────────────────┐ │
│ │ 项目（左固定） │ 总分 │ 标杆总分 │ 差值  │ 开源许可证 │ 版权合规 │ … │ 已知漏洞            │ │
│ │ CANN           │ 9.1  │ 9.6      │ -0.50 │ 10 / 10    │ 10 / 10  │ … │ 8 / 5               │ │
│ └────────────────────────────────────────────────────────────────────────────────────────┘ │
└────────────────────────────────────────────────────────────────────────────────────────────┘
┌ base-card 单项目下钻对比（默认隐藏，点击表格行后显示并滚动到可视区）──────────────────────────┐
│ CANN — 单项目下钻对比                                                                       │
│ ┌─────────────────────────────────┐ ┌─────────────────────────────────┐                   │
│ │        CANN vs nccl             │ │     CANN vs fluxcd/flux2        │                   │
│ │             ╱╲                  │ │             ╱╲                  │                   │
│ │ ● CANN      ● nccl              │ │ ● CANN      ● fluxcd/flux2      │                   │
│ └─────────────────────────────────┘ └─────────────────────────────────┘                   │
│ （无「指标得分明细」表；无对标项目时只展示 vs 业界标杆一张）                                    │
└────────────────────────────────────────────────────────────────────────────────────────────┘
```

交互约定：

| 行为           | 说明                                                                                                                                                                                                                                                                                                                                                                       |
| -------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 数据取数       | `/common/detail`（community-summary）取顶层社区行；对 `hasSubCommunity=1` 的社区并行请求 `security-project-list`，合并为对比数据行；并行请求 `security/compare-radar` 取三条雷达曲线；行内 `compare` 原样保留，不过滤；两张对比表按「社区 → 项目」树形展示（社区为父节点，`hasSubCommunity=1` 时挂子项目，子项目随社区一并拉取），无对标项目的行 `benchmarkName` 显示 `--` |
| 基准线来源     | 对比分析基准线与两条均值曲线均来自 `security/compare-radar`（`baseline` / `projectAvg` / `benchmarkAvg`）；评分看板基准线由面板自行请求 `industry-data(onlyBaseline=true)`；入口不下发 `baseline`                                                                                                                                                                          |
| 点击对比表行   | 选中该行（浅蓝高亮），展示行内单项目雷达并设置标题 `${项目} — 单项目下钻对比`，`scrollIntoView` 平滑滚动                                                                                                                                                                                                                                                                   |
| 再次点击其他行 | 更新下钻内容与高亮行，并再次滚动到下钻区块                                                                                                                                                                                                                                                                                                                                 |
| 单项目雷达     | 两张并排：`项目 vs 对标项目`（该行 `metrics` vs `compare.benchmarkMetrics`，红色参照线）、`项目 vs 业界标杆`（该行 `metrics` vs `compare-radar.baseline.metrics`，绿色参照线）；无对标项目的行只展示 vs 业界标杆一张；不采纳接口文档第 9 节「无映射时回退单雷达」的建议                                                                                                    |
| 雷达图         | 指标维度 = `metricConf`；满分 10；`splitNumber: 5` 画 5 圈网格但不显示刻度数字，数值由 tooltip 呈现；空值/负数按 0 绘制；图例置底                                                                                                                                                                                                                                          |
| 表格横向滚动   | 项目列左固定；指标列 `minWidth=120`                                                                                                                                                                                                                                                                                                                                        |
| 平均值口径     | 均值为后端聚合，前端不计算；叶子节点 = 无子社区的社区 + 有子社区的社区下项目；逐指标 `null` 不参与平均，全 `null` 该格 `status=na`，保留 2 位                                                                                                                                                                                                                              |

## 3. 组件结构

```text
engineering-security-view.vue            # 页签编排 + metricConf + 统一日期（不请求业务数据）
├── page-shell.vue                       # 全局顶栏：品牌 + 页签 + 日期
├── score-dashboard-panel.vue            # 评分看板内容容器
│   ├── score-tab-header.vue             # 子头部：面包屑（吸顶）
│   ├── 社区/项目全指标矩阵（现有 summary 逻辑 + 业界数据展示开关）
│   │   └── metric-cell.vue              # 可选对比值展示
│   ├── repo-list.vue                    # 仓库列表（启用分页）
│   └── repo-detail.vue                  # 仓库明细（不改）
├── industry-data-panel.vue              # 业界数据（自行请求全量）
│   ├── base-table.vue
│   └── metric-cell.vue                  # 指标列（按 light 着色）
└── compare-analysis-panel.vue           # 对比分析
    ├── radar-compare-chart.vue          # 汇总：vs 业界标杆
    ├── radar-compare-chart.vue          # 汇总：vs 对标项目
    ├── base-table.vue                   # 全项目 vs 对标项目（社区→项目树形，指标列复用 metric-cell）
    ├── base-table.vue                   # 全项目 vs 业界标杆（社区→项目树形，指标列复用 metric-cell）
    ├── radar-compare-chart.vue          # 下钻：vs 对标项目
    └── radar-compare-chart.vue          # 下钻：vs 业界标杆
```

组件职责约定：

| 组件                            | 职责                            | 说明                                                                                                                       |
| ------------------------------- | ------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| `engineering-security-view.vue` | 页签编排、`metricConf`/共享日期 | 不承载任何页签内容，保持薄壳；不请求业务数据、不下发 `baseline`，模板直接向三个面板传 `:metric-conf` 与 `:date`            |
| `page-shell.vue`                | 品牌 + 页签 + 日期              | 不感知面包屑与评分看板内部状态                                                                                             |
| `score-dashboard-panel.vue`     | 评分看板全部状态与视图          | 面包屑、下钻上下文、社区/项目全指标矩阵、仓库列表与明细；自行请求 `industry-data(onlyBaseline=true)` 供表头标杆分数        |
| `score-tab-header.vue`          | 评分看板子头部                  | 仅面包屑                                                                                                                   |
| `metric-cell.vue`               | 单个指标单元格                  | 评分看板、业界数据、对比分析表共用；可选 `benchmark-metric`；有对比值时展示 `当前值 / 对标值`，两值各自按后端 `light` 着色 |
| `industry-data-panel.vue`       | 业界数据                        | 单表格不分页，自行请求全量；返回后直接映射行（首条为基准线）并加标签                                                       |
| `compare-analysis-panel.vue`    | 对比分析与行内单项目雷达        | 首次挂载并行请求社区汇总、子项目与 `compare-radar`；表格行点击仅切换本地选中态                                             |

## 4. 状态与数据流

```text
engineering-security-view
├── activeTab: 'score' | 'industry' | 'compare'   # 当前页签
├── TAB_PANELS / activeComponent                  # 页签 → 面板组件映射；activeComponent = TAB_PANELS[activeTab]
├── metricConf                                    # 指标配置，统一加载后传给三个面板
├── date                                          # 三个页签共享快照日，默认昨天
├── score-dashboard-panel
│   ├── view / drillCtx / summaryGeneration
│   ├── summaryRows / repoListScope / crumbs
│   ├── baseline                                  # 自行请求 industry-data(onlyBaseline=true)，初始挂载与日期变化时请求
│   └── showIndustry                              # 仅控制展示（不影响基准线请求）
├── industry-data-panel
│   ├── loading / error
│   └── rows: SecurityIndustryItem + index + metricMap
└── compare-analysis-panel
    ├── loading / error
    ├── rows: (SecurityCommunityItem | SecurityProjectItem) + compare
    ├── radar: SecurityCompareRadarData | null     # compare-radar 的 baseline/projectAvg/benchmarkAvg
    ├── drillBenchmarkSeries / drillBaselineSeries
    ├── visible（由 onActivated/onDeactivated 维护）
    └── selectedRowKey
```

页签缓存策略（强制）：

1. 内容区使用 `<keep-alive>` 包裹 `<component :is="activeComponent" :key="activeTab" :metric-conf="metricConf" :date="date" />`，只渲染当前页签；入口不构造 `panelProps`，除 `metricConf` 与 `date` 外不向面板传任何业务数据。
2. 首次切到某页签时才创建该面板组件（挂载并发请求）；切走时组件被 `keep-alive` 缓存，切回直接复用，不重新挂载。
3. 缓存内容包含：评分看板的 `view`、下钻上下文（社区/项目/仓库）、表格展开状态与滚动位置、「显示业界数据」开关状态；业界数据与对比分析的已加载数据、对比表选中行。
4. `date` 变化时：评分看板重新请求基准线（与开关状态无关）；评分看板与对比分析仅在激活状态下立即重拉（对比分析重拉社区汇总、子项目与 `compare-radar`）并记录 `lastFetchedDate`，非激活缓存面板在 `onActivated` 时比对 `date` 与 `lastFetchedDate`，不一致则补拉；业界数据面板不区分激活状态，只在初始挂载与 `date` 变化时请求，不做 `onActivated` 补拉。
5. 雷达图由所属面板的 `visible`（`onActivated/onDeactivated` 维护）通过 `v-if` 控制挂载，避免容器高度为 0 导致初始化异常。

数据加载：

1. 页面挂载后加载 `metricConf`，模板直接向三个面板传入 `metricConf` 与 `date`；入口不请求任何业务数据。
2. 评分看板自行请求基准线：组件初始挂载与 `date` 变化时调用 `getEngineeringSecurityIndustryData({ startDate: date, onlyBaseline: true })`（`watch(() => props.date, ..., { immediate: true })`），取 `data.benchmarks[0]` 存为 `baseline`，失败为 `null`；与 `showIndustry` 开关状态无关，表头 `标杆 {score}` 用它。
3. 评分看板面板挂载后加载社区汇总 `security-community-summary`（`includeMetrics=true`，带 `startDate=date`）；展开社区时加载 `security-project-list`（同样带 `startDate`）。每行含 `compare`。
4. 首次进入「业界数据」：调用 `getEngineeringSecurityIndustryData({ startDate: date })`，取 `data.benchmarks` 按返回顺序直接构建行与 `metricMap`（首条即基准线，标杆名与高亮均按 `isBaseline===1` 判定），前端不重排。
5. 首次进入「对比分析」：并行请求社区汇总、`hasSubCommunity=1` 社区的项目清单与 `/security/compare-radar`；前两者合并为对比行，两张汇总雷达与下钻标杆曲线取 `compare-radar` 的 `projectAvg` / `benchmarkAvg` / `baseline`；`compare-radar` 失败时两张雷达为空，但两张明细表仍展示。
6. 指标配置为空或 `compare-radar.baseline=null` 时各面板仍可展示基础列与明细表，不阻塞页面。

## 5. 接口契约

统一为 `POST`，走现有 `http` 封装与 `ResultData` 包装；分页接口返回 `PageResult`（`records/total/pageSize/page`）。

### 5.1 `/common/detail`（安全看板类 category）

请求字段沿用现有，新增/强调：

| 字段                | 类型    | 说明                                                   |
| ------------------- | ------- | ------------------------------------------------------ |
| `category`          | string  | `security-community-summary` / `security-project-list` |
| `startDate`         | string  | 快照日 `YYYY-MM-DD`                                    |
| `includeMetrics`    | boolean | 需要指标矩阵与对比时传 `true`                          |
| `communityId`       | number  | 项目清单必填，父社区 ID                                |
| `page` / `pageSize` | number  | 分页                                                   |

响应 `records[]` 在上述现有字段基础上新增：

| 字段      | 类型                    | 说明                            |
| --------- | ----------------------- | ------------------------------- |
| `compare` | IndustryCompare \| null | 业界对标对比数据；`null` 表示无 |

### 5.2 共享对象 `MetricCell`

| 字段       | 类型           | 说明                                    |
| ---------- | -------------- | --------------------------------------- |
| metricCode | string         | 指标码                                  |
| score      | number \| null | 得分（0-10）；NA/暂缓/未扫描为 `null`   |
| status     | string \| null | `scored` / `na` / `deferred` / `null`   |
| type       | string         | `rule` / `advice`                       |
| light      | number \| null | `1` 绿 / `2` 黄 / `3` 红；无值为 `null` |

前端对应类型为 `SecurityMatrixMetric`。

### 5.3 共享对象 `IndustryCompare`

按接口文档第 5 节，行内 `compare` 仅包含以下三个字段，基准线不随行下发：

| 字段             | 类型           | 说明                 |
| ---------------- | -------------- | -------------------- |
| benchmarkName    | string         | 该行映射的对标项目名 |
| benchmarkScore   | number \| null | 对标项目总分         |
| benchmarkMetrics | MetricCell[]   | 对标项目指标单元格   |

前端对应类型为 `SecurityIndustryCompare`；无对标时行内 `compare` 为 `null`（或 `benchmarkName` 为空）。评分看板业界基准线由 5.4 的 `onlyBaseline=true` 请求提供，对比分析基准线由 5.5 的 `compare-radar` 提供。

### 5.4 `POST /security/industry-data`

请求：

```json
{ "startDate": "2026-11-25", "onlyBaseline": true }
```

| 字段         | 类型    | 说明                                                                                            |
| ------------ | ------- | ----------------------------------------------------------------------------------------------- |
| startDate    | string  | 快照日 `YYYY-MM-DD`                                                                             |
| onlyBaseline | boolean | 为 `true` 时只返回 `isBaseline=1` 的基准线，供评分看板取 `baseline`；业界数据面板全量请求时不传 |

响应 `data`：

```json
{
  "benchmarks": [
    {
      "name": "fluxcd/flux2",
      "subjectType": "benchmark",
      "matchName": "fluxcd",
      "isBaseline": 1,
      "score": 9.6,
      "metrics": [
        {
          "metricCode": "LICENSE",
          "score": 10,
          "status": "scored",
          "type": "rule",
          "light": 1
        }
      ]
    }
  ]
}
```

`IndustryItem`：

| 字段        | 类型           | 说明                                               |
| ----------- | -------------- | -------------------------------------------------- |
| name        | string         | 标杆名                                             |
| subjectType | string         | 恒为 `benchmark`                                   |
| matchName   | string \| null | 映射到 ops 侧名称，可逗号分隔多个；无映射为 `null` |
| isBaseline  | number         | `1`=业界标杆基准线                                 |
| score       | number \| null | 总分                                               |
| metrics     | MetricCell[]   | 指标单元格                                         |

不分页，一次返回全部标杆行。

### 5.5 `POST /security/compare-radar`

对比分析页两张汇总雷达的数据源，三条曲线由后端聚合下发。

请求：

```json
{ "startDate": "2026-11-26" }
```

| 字段      | 类型   | 说明                |
| --------- | ------ | ------------------- |
| startDate | string | 快照日 `YYYY-MM-DD` |

响应 `data`：

```json
{
  "baseline": {
    "name": "fluxcd/flux2",
    "score": 9.6,
    "nodeCount": null,
    "metrics": []
  },
  "projectAvg": { "name": null, "score": null, "nodeCount": 24, "metrics": [] },
  "benchmarkAvg": {
    "name": null,
    "score": null,
    "nodeCount": 12,
    "metrics": []
  }
}
```

| 字段         | 类型                | 说明                                                                    |
| ------------ | ------------------- | ----------------------------------------------------------------------- |
| baseline     | RadarSeries \| null | 业界标杆基准线；`null` 表示无基准线，雷达只画项目均值曲线               |
| projectAvg   | RadarSeries         | 全部项目/社区逐指标均值（雷达「全部项目」曲线）                         |
| benchmarkAvg | RadarSeries         | 对标项目逐指标均值，仅统计有 `compare` 映射的行（雷达「对标项目」曲线） |

`RadarSeries`：

| 字段      | 类型           | 说明                                                 |
| --------- | -------------- | ---------------------------------------------------- |
| name      | string \| null | 曲线名，`baseline` 为标杆名；均值曲线为 `null`       |
| score     | number \| null | 总分，仅 `baseline` 有值                             |
| nodeCount | number \| null | 参与均值的节点行数，仅均值曲线有值                   |
| metrics   | MetricCell[]   | 逐指标单元格，按 `metricConf` 顺序，`null` 得分即 NA |

口径说明：

- 均值为后端聚合，前端不计算；叶子节点 = 无子社区的社区 + 有子社区的社区下项目，与明细表行一致。
- 逐指标 `null` 得分不参与平均；全 `null` 时该格 `status=na`；均值保留 2 位。
- 对标均值按行统计：同一标杆被多行映射则多次参与，与「全部项目均值」口径对齐。

前端对应类型为 `SecurityRadarSeries`、`SecurityCompareRadarData`。

### 5.6 `POST /security/repo-matrix`（不兼容变更）

请求新增：

| 字段      | 类型           | 说明                                            |
| --------- | -------------- | ----------------------------------------------- |
| page      | number         | 页码，从 1 开始，默认 1                         |
| pageSize  | number         | 每页大小，默认 20，上限 100                     |
| sortField | string \| null | 白名单 `scoreRule` / `scoreAll`（指标列不排序） |
| sortRule  | string \| null | `asc` / `desc`，默认 `desc`                     |

响应 `data` 为 `PageResult`：

```json
{
  "records": [
    {
      "repoId": 1,
      "repoName": "ascend/cann",
      "repoUrl": "https://...",
      "scoreRule": 7.12,
      "scoreAll": 6.85,
      "light": 2,
      "scanTime": "2026-11-23 03:12:00",
      "metrics": [
        {
          "metricCode": "LICENSE",
          "score": 5.64,
          "status": "scored",
          "type": "rule",
          "light": 3
        }
      ]
    }
  ],
  "total": 1157,
  "pageSize": 20,
  "page": 1
}
```

`records` 行结构不变；前端移除本地排序，`scoreRule`/`scoreAll` 表头排序改传 `sortField`/`sortRule`。

## 6. 列定义

### 6.1 业界数据

| 列         | prop         | 宽度 | 对齐 | 说明                                                                   |
| ---------- | ------------ | ---- | ---- | ---------------------------------------------------------------------- |
| 项目       | `name`       | 200  | 左   | 左固定；标杆行加粗 + 「业界标杆」标签                                  |
| 总分       | `score`      | 90   | 居中 | 按后端 `light` 着色（1 绿 / 2 黄 / 3 红）                              |
| 指标列 × N | `metricCode` | 110  | 居中 | 顺序 = `metricConf`，复用 `metric-cell`（按 `light` 着色），不放派生列 |

### 6.2 全项目 vs 对标项目

树形：社区为父节点，展开显示子项目；父行与子行均可点击下钻。

| 列         | prop             | 宽度          | 说明                                      |
| ---------- | ---------------- | ------------- | ----------------------------------------- |
| 项目       | `projectName`    | 200（左固定） | 点击行展示单项目雷达                      |
| 规则项总分 | `scoreRule`      | 92            | 按后端 `light` 着色（1 绿 / 2 黄 / 3 红） |
| 对标项目   | `benchmarkName`  | 180           | 本表仅保留 `benchmarkName` 非空的行       |
| 对标总分   | `benchmarkScore` | 100           | 按后端 `light` 着色（`compare.light`）    |
| 差值       | `diff`           | 90            | 项目 − 对标，正 `+` 绿 / 负 红 / NA       |
| 指标列 × N | `metricCode`     | 120           | `项目分 / 对标分`                         |

### 6.3 全项目 vs 业界标杆

树形：与 6.2 相同的社区 → 项目结构。

| 列         | prop             | 宽度          | 说明                                      |
| ---------- | ---------------- | ------------- | ----------------------------------------- |
| 项目       | `projectName`    | 200（左固定） | 点击行展示单项目雷达                      |
| 规则项总分 | `scoreRule`      | 92            | 按后端 `light` 着色（1 绿 / 2 黄 / 3 红） |
| 标杆总分   | `benchmarkScore` | 100           | 按后端 `light` 着色（`baseline.light`）   |
| 差值       | `diff`           | 90            | 项目 − 标杆，正 `+` 绿 / 负 红 / NA       |
| 指标列 × N | `metricCode`     | 120           | `项目分 / 标杆分`                         |

## 7. 计算与展示规则

| 场景                   | 规则                                                                                                                                                                                            |
| ---------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 分数展示               | `formatBenchmarkScore`：`null/undefined` 显示 `NA`，其余原样 `String(score)`；不处理小数位数、不特殊处理负数                                                                                    |
| 指标单元格（评分看板） | 颜色只取后端 `light`（`1` 绿 / `2` 黄 / `3` 红），无 `light` 灰色；分数类空值（`status=null`、无指标、`score` 为空、`na`）统一 `NA`、`deferred` 显示「暂缓」；不做差值判断或分数阈值兜底        |
| 指标单元格（业界数据） | 复用 `metric-cell`，颜色只取后端 `light`，`na`/`deferred`/未扫描文案同上；总分列只显示分数、不着色                                                                                              |
| 表头标杆               | 取评分看板自行请求的基准线 `metrics` 构建 `metricCode → score`；列名下展示 `标杆 {score}`，缺失显示 `标杆 NA`；基准线为空时不展示                                                               |
| 对标单元格             | `当前值 / 对标值`；对标值取该行 `compare.benchmarkMetrics` 同 `metricCode` 分数；两值各自按自身 `light` 着色                                                                                    |
| 对比表指标单元格       | 复用 `metric-cell`：项目分与参照分各自按后端 `light` 着色（1 绿 / 2 黄 / 3 红）；`na`/`deferred`/未扫描文案同指标单元格；缺分显示 `NA`                                                          |
| 差值                   | 项目分 − 参照分，先归一化到 2 位小数，正数加 `+`；正绿（`text-emerald-600`）负红（`text-red-600`），持平中性灰（`text-slate-600`）并显示 `0.00`；缺分显示 `NA`                                  |
| 空值口径               | 分数类空值统一 `NA`（`EMPTY_SECURITY_TEXT`），名称类空值（对标项目名、标杆项目名）统一 `--`（`EMPTY_VALUE`）；同一张表不再混用                                                                  |
| 竞态防护               | 评分看板、业界数据、对比分析各自维护请求序号 `loadSeq`；响应落地前校验序号，过期响应直接丢弃，避免快速切日期被旧数据覆盖                                                                        |
| 平均值                 | 由 `compare-radar` 后端聚合：逐指标 `null` 不参与平均，全 `null` 该格 `status=na`，保留 2 位；前端不计算                                                                                        |
| 雷达图                 | 汇总：`compare-radar` 的 `projectAvg` + `baseline`、`projectAvg` + `benchmarkAvg`；下钻：单项目 vs 对标项目（红色参照线）与单项目 vs `compare-radar.baseline`（绿色参照线）；空值/负数按 0 绘制 |

## 8. 样式规范

- 容器：复用现有 `.base-card`（白底、圆角、`p-5`），卡片标题 `text-sm font-semibold text-slate-800`，副标题/说明 `text-xs text-slate-500`。
- 评分看板子头部：`sticky top-0 z-30 bg-slate-50/95 px-5 py-2.5 backdrop-blur border-b border-slate-200`，与内容区留出间距。
- 数值：统一 `tabular-nums`。
- 表格：`base-table` 默认斑马纹/边框样式；标杆行 `bg-blue-50/40`，选中行 `bg-blue-50/60`。
- 图表：汇总雷达与行内单项目雷达统一使用组件默认高度 520px（调用方不传 `height`），标题居中；项目平均用蓝色（`#3b82f6`）、基准线用绿色（`#10b981`）、对标项目参照线用红色（`#ef4444`），不新增主题。
- 响应式：汇总雷达区 `grid grid-cols-1 gap-5 xl:grid-cols-2`；窄屏纵向堆叠。

## 9. 状态与异常

| 状态                 | 表现                                                                                                                                              |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| 加载中               | 卡片区域 `v-loading`                                                                                                                              |
| 接口失败             | 评分看板/对比分析卡片内显示「数据加载失败」占位，不影响页签切换；业界数据面板不单独提示，保留表格空态                                             |
| 空数据               | 对比分析显示 `el-empty`「暂无可对比项目」；业界数据为空时表格展示空态                                                                             |
| 缺分                 | 单元格 `NA`，灰色，不参与后端均值聚合                                                                                                             |
| `compare=null`       | 评分看板该行不展示对标值、不着色；「对标项目」列显示 `--`（名称类空值）                                                                           |
| 指标配置为空         | 仅展示基础列（项目/对标项目/总分）与基础对比列                                                                                                    |
| `baseline=null`      | 评分看板基准线请求失败或为空时表头不展示标杆分数；对比分析 `compare-radar.baseline=null` 时「vs 业界标杆」雷达只画项目均值、标杆表参照分显示 `NA` |
| `compare-radar` 失败 | 两张汇总雷达为空，两张明细表与下钻仍正常展示                                                                                                      |
| 行无对标项目         | 单项目卡片只展示「vs 业界标杆」一张雷达                                                                                                           |
| 日期变化             | 评分看板重新请求基准线（初始挂载与日期变化）；三个页签均按新快照重新取数（对比分析重拉 `compare-radar`）                                          |

## 10. 涉及文件

| 文件                                                                             | 操作           | 说明                                                                                                                                                                                                                                                                                           |
| -------------------------------------------------------------------------------- | -------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/types/engineering-security.ts`                                              | 修改           | 新增 `SecurityIndustryCompare`（仅 `benchmarkName/benchmarkScore/benchmarkMetrics`）、`SecurityIndustryItem`、`SecurityIndustryData`、`SecurityRadarSeries`、`SecurityCompareRadarData`；行内 `compare`；分页参数                                                                              |
| `src/api/dashboard/engineering-security.ts`                                      | 修改           | `industry-data` 带 `startDate` / `onlyBaseline`；新增 `getEngineeringSecurityCompareRadar`；`repo-matrix` 返回 `PagerData`；移除 `compare-data`                                                                                                                                                |
| `src/views/dashboard/engineering-security/config/benchmark.ts`                   | 修改           | 分数/差值格式与着色、表头 `subLabel` 辅助、雷达图 option；删除 `formatCompareScore`、无引用的 `toMetricScoreMap`，`buildBaselineSubLabelMap` 简化为 `new Map(...)`，`formatBenchmarkScore` 空值→`NA`；引用 `light-status` 导出的 `EMPTY_SECURITY_TEXT`，差值先 `toFixed(2)` 归一化、持平中性色 |
| `src/views/dashboard/engineering-security/config/columns.ts`                     | 修改           | 业界数据列改为 `name/score`；指标列支持 `subLabel`；三处指标列定义抽取为 `buildMetricLeafColumns` 复用                                                                                                                                                                                         |
| `src/views/dashboard/engineering-security/components/page-shell.vue`             | 修改           | 全局顶栏：品牌 + 页签 + 日期                                                                                                                                                                                                                                                                   |
| `src/views/dashboard/engineering-security/components/score-tab-header.vue`       | 修改           | 仅面包屑（移除日期）                                                                                                                                                                                                                                                                           |
| `src/views/dashboard/engineering-security/components/score-dashboard-panel.vue`  | 修改           | 自行请求 `industry-data(onlyBaseline=true)` 基准线（初始挂载与日期变化，与开关无关）；行内 `compare` 展示；表头标杆；「对标项目」列 `项目名 (分数)`；开关仅控制展示                                                                                                                            |
| `src/views/dashboard/engineering-security/components/metric-cell.vue`            | 修改           | 评分看板、业界数据、对比分析表共用；当前值与对标值各自按后端 `light` 着色                                                                                                                                                                                                                      |
| `src/views/dashboard/engineering-security/components/industry-data-panel.vue`    | 修改           | 新字段、`isBaseline` 标签、`startDate`                                                                                                                                                                                                                                                         |
| `src/views/dashboard/engineering-security/components/compare-analysis-panel.vue` | 修改           | 并行请求 `/common/detail`、子项目与 `compare-radar`；两张汇总雷达与下钻标杆曲线取 `compare-radar`；不接收 `baseline`                                                                                                                                                                           |
| `src/views/dashboard/engineering-security/components/repo-list.vue`              | 修改           | 启用分页，`handleTableData` 读取 `PageResult`                                                                                                                                                                                                                                                  |
| `src/views/dashboard/engineering-security/engineering-security-view.vue`         | 修改           | 薄壳编排：`metricConf` + `date`，直接传三面板；不请求业务数据、不下发 `baseline`                                                                                                                                                                                                               |
| `src/plugins/charts/echarts.ts`                                                  | 修改           | 注册雷达图（已完成）                                                                                                                                                                                                                                                                           |
| `mock/engineering-security.mock.ts`                                              | 修改（不提交） | 业界数据新契约；补 `common/detail` 的 `compare` 示例                                                                                                                                                                                                                                           |
| `src/views/dashboard/engineering-security/config/light-status.ts`                | 修改           | 导出分数类空值常量 `EMPTY_SECURITY_TEXT='NA'`，单元格空值统一走该常量                                                                                                                                                                                                                          |
| `src/views/dashboard/engineering-security/__tests__/`（8 个文件）                | 新增           | `light-status`、`benchmark-config`、`compare-analysis-panel`、`score-dashboard-panel`、`industry-data-panel`、`radar-compare-chart`、`page-shell`、`small-components` 共 65 例                                                                                                                 |

## 11. 测试计划

- 单测：`__tests__/` 共 9 个文件 65 例，覆盖分数格式化（分数类空值→`NA`、名称类空值→`--`）、差值正负/持平/浮点残差、`subLabel` 生成、扁平列顺序、三个面板的挂载与取数、过期响应丢弃（`loadSeq`）、`isBaseline` 定位标杆、雷达 option 结构。
- 类型检查：`npm run type-check`。
- 手动验证：三页签切换与缓存、统一日期、评分看板「显示业界数据」展示（表头标杆、对标项目列 `项目名 (分数)`、两值各按后端 `light` 着色）、业界数据标签、两张汇总雷达（vs 业界标杆 / vs 对标项目，均取 `compare-radar`）、两张对比表（差值列按数值正负着色）、行内两张单项目雷达（无对标仅标杆）、仓库分页与后端排序、空数据/缺分/`compare=null`/`compare-radar` 失败占位。

## 12. 风险与缓解

- **接口未就绪**：先用 mock 自测；契约固化在本文，后端实现前相关区块显示加载失败占位。
- **`repo-matrix` 不兼容变更**：旧数组响应会让分页总数异常，需与后端同步发布；前端只认 `PageResult`。
- **指标列过多**：表头与项目列固定，横向滚动；对比表指标列宽 120 保证可读。
- **雷达图指标拥挤**：图例底部可滚动，指标名 11px。
- **对标数据缺失**：`compare=null` 时按无对标处理；评分看板 `baseline=null` 时表头标杆分数显示 `NA`，不影响主评分展示；对比分析 `compare-radar.baseline=null` 时标杆表参照分显示 `NA`、雷达只画项目均值，`compare-radar` 失败时两张雷达为空但两张明细表仍可用。

## 13. 跨仓影响

`openlibing-ops` 需按第 5 节契约新增/调整接口：`common/detail` 行内 `compare`（仅 `benchmarkName/benchmarkScore/benchmarkMetrics`）、新增 `industry-data`（支持 `onlyBaseline`）、新增 `compare-radar`（后端聚合三条雷达曲线）、`repo-matrix` 分页化、下线 `compare-data`。前端 mock 与后端实现字段保持一致即可切换。
