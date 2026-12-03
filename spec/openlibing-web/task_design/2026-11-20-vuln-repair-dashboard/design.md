# vuln-repair-dashboard — 技术设计

## 方案概述

在漏洞概览页新增「漏洞修补」页签容器，`sloDashboard/` 与 `warningDashboard/` 抽为独立子组件挂载；接口层与明细抽屉复用概览页 `vulnOverview/api.ts` 与 `SloDetailDrawer` 体系；导出全部走同步文件流（exportWarningBucket / /view/exportStatistics / 双契约 exportDetails）。

## 架构决策

| 决策                   | 说明                                                                                                                                                                                                                                                                                                                                             |
| ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 看板组件化             | `sloDashboard/`（index.vue + chart.ts）、`warningDashboard/`（index.vue）独立目录，容器页 `vulnRepair/index.vue` 仅挂载与页签/筛选管理，避免概览页继续膨胀。                                                                                                                                                                                     |
| 复用概览页接口层与抽屉 | API 与明细抽屉复用 `vulnOverview/`（getSloFixEditionData、getSloWarningBucketData、getStatisticsTable、exportDetails、SloDetailDrawer），等级/时间上下文透传与概览页同一套参数构造。                                                                                                                                                             |
| 单次请求树表共用       | SLO 看板产品级柱状图与项目树表格共用同一次 `getSloFixEditionData` 请求；树模式与维度模式分别用 treeSeq/dimensionSeq 序列号防竞态，取消中的请求不再清空已展示数据。                                                                                                                                                                               |
| 预警单月口径           | 预警图表与表格统一取结束月单月（singleMonthRange），跨月查询会累加多份快照；预警表格由分桶数据推导两级表头（分段式/累计式列宽随模式取值）。                                                                                                                                                                                                      |
| 下钻标签映射           | 预警表格列各自映射 detailTagType（notDueTotalCount、fixedBeforeDueCount、warning{Segment/Cumulative}_ + bucket code）；'--' 未交付指标单元格不下钻。                                                                                                                                                                                             |
| 导出三通道             | ① 预警整体汇总：exportWarningBucket（模式化文件名、in-flight 置灰）；② SLO 明细表：/view/exportStatistics 同步 xlsx（与概览页状态分布导出同接口，未选项目回退整树项目 ID，加载中/导出中置灰）；③ 明细抽屉导出：detailTagType 命中预警标签走旧版 /overview/exportDetails 契约（type/projectId/product 必填），否则走 /view/exportDetails 新契约。 |
| 全局 loading 解除      | 概览/修补查询关闭全局 loading 并取消陈旧重复请求，避免请求阻塞页签切换；项目切换后概览刷新延迟到其页签激活时执行。                                                                                                                                                                                                                               |
| 入口差异化             | 运营看板入口隐藏修补页签（prop 控制）；页签懒加载门控，仅首次激活拉取。                                                                                                                                                                                                                                                                          |
| 抽屉宽度对齐           | 漏洞修补下钻明细抽屉宽度对齐概览页抽屉（w-[70%] min-w-[720px] max-w-[1100px]）。                                                                                                                                                                                                                                                                 |

## 涉及文件

| 文件                                                       | 操作      | 说明                                                                                       |
| ---------------------------------------------------------- | --------- | ------------------------------------------------------------------------------------------ |
| `views/cve/vulnRepair/index.vue`                           | 新增      | 页签容器：筛选行、二级卡片页签、子面板挂载、懒加载、projectName prop 透传                  |
| `views/cve/vulnRepair/sloDashboard/index.vue` + `chart.ts` | 新增      | SLO 看板：分段切换器、分组柱状图、明细表、导出、树/维度双模式                              |
| `views/cve/vulnRepair/warningDashboard/index.vue`          | 新增      | 预警看板：双模式切换、分组柱状图、明细表（bucket 推导两级表头）、exportWarningBucket 导出  |
| `views/cve/vulnRepair/RepairDetailDrawer.vue`              | 新增/修改 | 漏洞修补下钻明细抽屉（复用概览页接口、宽度对齐、severity None 档、等级预选）               |
| `views/cve/vulnOverview/api.ts`                            | 修改      | 共用接口层：SLO/预警/明细/导出（含预警口径旧版 exportDetails 分支、exportStatusDistTable） |
| `views/cve/vulnerabilityOverview.vue` / `cveHome.vue`      | 修改      | 修补页签挂载与页签交互                                                                     |
| `views/cve/vulnOverview/VulnTabBar.vue`                    | 修改      | 页签样式对齐设计稿、下划线收敛                                                             |
| `views/digitalOperation/vulnOperationDashboard/index.vue`  | 修改      | 运营看板入口隐藏修补页签                                                                   |
| `i18n/{en,zh}/cve.js`                                      | 修改      | vulnRepair.slo 与 warningDashboard 命名空间词条                                            |

## 风险 & 缓解

- **后端枚举未定**（metricId 分段/累计、是否达成 SLO 筛选参数、severity None 取值）：前端用 WARNING_METRIC_ID 常量集中占位，确认后单点替换。
- **拆分行不可下钻**：getDetails 必传单 projectId，拆分行数字置为不可点，等后端跨项目明细支持后开放。
- **导出为同步文件流**：大数据量导出依赖后端同步接口性能；导出中置灰防重复点击作为前端侧缓解。
- **页签懒加载时序**：子面板首次激活才拉取 + 全局 loading 解除，避免概览查询阻塞页签切换。

## 跨仓影响

- openlibing-vulnerability：/overview 契约（getSloFixEditionData、getSloWarningBucketData、getStatisticsTable、exportWarningBucket、exportDetails 双契约、/view/exportStatistics）由后端配套交付；联调遗留项见 proposal.md。
