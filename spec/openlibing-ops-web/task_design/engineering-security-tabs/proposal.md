# 工程安全运营看板三页签改造

## 需求背景

当前「工程安全运营看板」只展示内部社区/项目/仓库的安全评分矩阵，缺少与业界标杆的横向参照，无法直观看出差距。需要在保留现有评分看板能力的前提下，补充业界标杆数据与对比分析能力。

本版按《接口文档-安全合规看板业界对标》新契约调整：对标数据随 `/common/detail` 行内下发（仅 `benchmarkName`、`benchmarkScore`、`benchmarkMetrics`）；评分看板业界基准线由评分看板面板自行请求 `/security/industry-data`（`onlyBaseline=true`）；对比分析的两张汇总雷达改由新增 `/security/compare-radar` 后端聚合，前端不再自行求均值；业界数据改为独立接口，仓级矩阵改为真分页，并移除原 `security/compare-data` 方案。

## 功能描述

在模块顶部增加三个页签，三个页签共享顶部日期快照：

1. **评分看板**：保留现有实现（社区/项目矩阵、下钻仓库列表、仓库指标明细）。
   - 矩阵卡片标题栏增加「显示业界数据」开关，默认关闭；**开关仅控制展示**，基准线由面板在初始挂载与日期变化时自行请求，对标数据随 `/common/detail` 行内 `compare` 下发，不额外请求对标。
   - 开关打开时：
     - 指标列表头第二行展示标杆分数 `标杆 {score}`，取评分看板自行请求的基准线 `metrics`；缺失显示 `标杆 NA`。
     - 项目行/社区行指标列展示 `当前分值 / 对标分值`；对标分取该行 `compare.benchmarkMetrics` 同 `metricCode` 分数。
     - 表格新增「对标项目」列，展示 `项目名 (分数)`；无对标只显示 `--`（名称类空值），有对标但缺分显示 `(NA)`。
     - 单元格颜色只取后端 `light`：当前值与对标值各自按自身 `light` 着色（1 绿 / 2 黄 / 3 红），不做前端差值判断或分数阈值兜底。
   - 开关关闭时恢复现有单值展示。
2. **业界数据**：展示业界标杆项目汇总表。
   - 数据源改为 `POST /security/industry-data`，请求 `{ startDate }`，响应 `{ benchmarks: IndustryItem[] }`。
   - 单表格、不分页；`isBaseline=1` 行由后端返回在首条并加「业界标杆」标签。
   - 列为：项目、总分、各指标列；指标列与评分看板一致且不分组，**不包含漏洞响应率等派生列**。
   - 不展示「对标项目（ops 侧）」列。
   - 指标单元格复用 `metric-cell`，按后端 `light` 着色；总分列只显示分数、不着色，缺失显示 NA。
3. **对比分析**：取数与展示按接口文档。
   - 取数：`/common/detail`（`security-community-summary`，`includeMetrics=true`）+ 对 `hasSubCommunity=1` 的社区并行请求 `security-project-list` + 并行请求 `/security/compare-radar`；前两者合并为对比数据行，行内 `compare` 原样保留。
   - 汇总雷达一「全部项目 vs 业界标杆」：`compare-radar` 的 `projectAvg` + `baseline`。
   - 汇总雷达二「全部项目 vs 对标项目」：`compare-radar` 的 `projectAvg` + `benchmarkAvg`（红色参照 `#ef4444`）。
   - 基准线名称/总分/指标均取自 `compare-radar.baseline`，对比分析面板不接收 `baseline` prop；`compare-radar` 失败时两张雷达为空，两张明细表仍展示。
   - 全项目 vs 对标项目表：项目、总分、对标项目、对标总分、差值、各指标「项目分 / 对标分」；仅保留 `benchmarkName` 非空的行；指标单元格复用 `metric-cell`，两值各按后端 `light` 着色。
   - 全项目 vs 业界标杆表：项目、总分、标杆总分、差值、各指标「项目分 / 标杆分」；指标单元格同样按后端 `light` 着色。
   - 点击表格行，在页面下方内联展示「单项目下钻对比」卡片：两张雷达（项目 vs 对标项目、项目 vs 业界标杆）；无对标项目的行只展示 vs 业界标杆一张。
   - 下钻保持两张雷达，不采纳接口文档第 9 节「无映射时回退单雷达」的建议。
   - 不展示指标得分明细表。
4. **代码仓矩阵分页**：`/security/repo-matrix` 改为 `PageResult`，仓库列表启用分页器，`scoreRule`/`scoreAll` 排序改为后端全局排序（`sortField`/`sortRule`）。
5. **页签缓存**：三个页签首次访问时才挂载，之后切换复用已缓存的组件实例、不销毁；切回时保留评分看板层级、日期、开关状态、业界数据/对比分析已加载数据和选中行，不重复请求。

**不做**：

- 不实现后端数据接口（后端按接口文档提供；本地用 mock 自测）。
- 不提供业界数据的编辑/维护界面。
- 不再使用 `security/compare-data`，也不在前端拼装对标数据与均值。
- 除「显示业界数据」开关外，不改变评分看板原有计算与交互。
- 不提供漏洞响应率等派生指标列。

## 验收标准

- [ ] 顶栏出现「评分看板 / 业界数据 / 对比分析」三个页签，切换正常，切回评分看板不丢失已下钻层级。
- [ ] 顶部日期筛选对三个页签统一生效（默认昨天，禁用未来日期）；修改日期后当前页签按新快照重新取数，切回其他已缓存页签时按新日期补拉。
- [ ] 评分看板矩阵卡片有「显示业界数据」开关；打开后项目行/社区行指标列显示 `当前值 / 对标值`，表头第二行显示 `标杆 {score}`，并出现「对标项目」列（`项目名 (分数)`，无对标显示 `--`）。
- [ ] 指标单元格颜色只取后端 `light`（1 绿 / 2 黄 / 3 红），当前值与对标值各自着色；不做前端差值判断或分数阈值兜底。
- [ ] 开关切换不重复请求对标数据；切页签后开关状态保持。
- [ ] 业界数据表单表格不分页，`isBaseline=1` 行在首条并带「业界标杆」标签，指标列与评分看板一致且不含漏洞响应率。
- [ ] 对比分析包含「全部项目 vs 业界标杆」「全部项目 vs 对标项目」两张汇总雷达、两张对比表，以及行内「单项目下钻对比」卡片（两张雷达），且没有指标得分明细；两条均值曲线与基准线均取自 `compare-radar`，前端不求均值。
- [ ] 对比分析数据覆盖顶层社区行及 `hasSubCommunity=1` 社区的并行子项目行，并并行请求 `compare-radar`；行内 `compare` 原样保留；「全项目 vs 对标项目」表只保留 `benchmarkName` 非空的行。
- [ ] 代码仓矩阵启用分页器，翻页与 `scoreRule`/`scoreAll` 排序均由后端返回全局结果。
- [ ] 差值 = 项目分 − 参照分，正数带 `+` 且绿色，负数红色，持平显示 `0.00` 中性色；缺分显示 NA 且不着色。
- [ ] 指标配置为空、单项分数缺失、对标数据为空时均有合理占位：基础列仍展示，分数类空值统一显示 NA、名称类空值统一显示 `--`，`compare=null` 按无对标处理；评分看板基准线为空或请求失败时表头不展示标杆分数，对比分析 `compare-radar.baseline=null` 时标杆表参照分与雷达基准线显示 NA；`compare-radar` 失败时两张雷达为空但明细表仍展示。
- [ ] 相关单测与 `type-check` 通过。

## 影响范围

- 仓库：`openlibing-ops-web`
- 模块：`src/views/dashboard/engineering-security`（页面、组件、配置、API 类型）
- 接口变更：
  - `/common/detail`（`security-community-summary`、`security-project-list`）新增行内 `compare`（仅 `benchmarkName`、`benchmarkScore`、`benchmarkMetrics`）。
  - 新增 `/security/industry-data`，支持 `onlyBaseline=true` 只返回业界基准线。
  - 新增 `/security/compare-radar`，返回 `baseline` / `projectAvg` / `benchmarkAvg` 三条雷达曲线（均值为后端聚合）。
  - `/security/repo-matrix` 改为分页响应。
  - 移除 `/security/compare-data`。
- 跨仓依赖：`openlibing-ops` 按上述契约提供接口。
