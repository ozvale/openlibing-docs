# vuln-overview-redesign — 技术设计

## 方案概述

按 Figma 设计稿重构漏洞概览页并新增漏洞运营看板入口：双入口复用同一概览页组件（`vulnerabilityOverview.vue`），通过可选 `projectTreeLoader` prop 差异化项目筛选数据源；概览数据/导出切换后端 `/overview/view` 新契约；状态分布表格数字下钻复用明细抽屉并回填筛选。

## 架构决策

| 决策                 | 说明                                                                                                                                                                                                                                              |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 薄包装页复用而非复制 | 运营看板入口 `vulnOperationDashboard/index.vue` 仅 28 行，挂载概览页并注入差异化 `projectTreeLoader`；避免两份页面代码漂移。CSS 变量校正无版本切换行带来的撑高偏移。                                                                              |
| 双入口展示口径差异   | 漏洞视图入口：显示社区名/当前空间、项目行默认展开、概览查询限定框架选中项目；运营看板入口：隐藏社区名与当前空间、项目行默认收起、全项目树筛选。                                                                                                   |
| getDetails 双模式    | 状态分布下钻走 /view 新契约（getDetails + detailTagType + level）；其余场景（SLO 明细等）暂保留旧契约，降低一次性切换风险。                                                                                                                       |
| 导出口径             | 主表导出保持 `exportEditions` 同步文件流（曾切全局导出中心 useExportTaskSubmit，因后端接口未任务化于 11-26 撤销）；抽屉导出走 `/view/exportDetails`，metricId 按状态分布/安全通告/等级分组映射，按等级口径首档推导、筛选映射数组兜底 fixLevel34。 |
| level 参数统一构造   | `buildLevelParam` 统一构造 OR 匹配参数（空/空数组不筛选），明细查询与导出共用，保证口径一致。                                                                                                                                                     |
| 筛选回填机制         | `filterDropdown` 新增 `initChecked` prop 经 `myTable` 透传：面板关闭未确认时勾选态回填，修复图标高亮/面板勾选与真实过滤条件脱节。                                                                                                                 |
| SLO 达成率归一化     | 新增 `sloDisplayRate`：totalCount 与 unachievedCount 均为 0 时按 100% 展示，环形图与概要卡文字统一走该口径，避免后端除零下发的 0% 误读。                                                                                                          |

## 涉及文件

| 文件                                                       | 操作 | 说明                                                                                                                                   |
| ---------------------------------------------------------- | ---- | -------------------------------------------------------------------------------------------------------------------------------------- |
| `views/digitalOperation/vulnOperationDashboard/index.vue`  | 新增 | 运营看板薄包装页（路由挂载 + projectTreeLoader 注入 + 撑高校正）                                                                       |
| `router/routes/modules/menu.ts`                            | 修改 | 新增漏洞运营看板菜单（auth=`loophole_view:query`）                                                                                     |
| `views/cve/vulnerabilityOverview.vue`                      | 重构 | Figma 重设计：筛选栏/概要卡/图表卡/状态分布表格/下钻联动；projectTreeLoader prop                                                       |
| `views/cve/vulnOverview/SloDetailDrawer.vue`               | 修改 | 状态分布下钻明细、severity None「无」标签、导出防重、高度适配                                                                          |
| `views/cve/vulnOverview/api.ts`                            | 重构 | /view 新契约接口（getStatistics/getStatisticsTable/exportStatistics/getDetails/exportDetails 双模式）、buildLevelParam、exportEditions |
| `views/cve/vulnOverview/chart.ts` / `types.ts`             | 修改 | 图表配置与类型随新契约调整                                                                                                             |
| `views/cve/vulnOverview/VulnTabBar.vue`                    | 修改 | 页签收敛为概览单页签、样式对齐设计稿                                                                                                   |
| `components/filterDropdown.vue` / `components/myTable.vue` | 修改 | initChecked 回填机制透传                                                                                                               |
| `views/cve/cveHome.vue`                                    | 修改 | 页签切换微调                                                                                                                           |
| `i18n/{en,zh}/cve.js`                                      | 修改 | 新增/调整词条                                                                                                                          |

## 风险 & 缓解

- **后端契约演进中**：level 参数为交付期间新增、version 参数待支持——前端已按参数可选设计，字段就绪后无需结构性改动。
- **双入口口径漂移**：入口差异集中在包装页注入的 prop 与少量展示开关，避免在页面内散落 if 判断。
- **导出契约反复**：全局导出中心切换已撤销一次（后端仍为同步接口）；后续若接口任务化，需重新评估 useExportTaskSubmit 接入。

## 跨仓影响

- openlibing-vulnerability：/overview/view 契约（getDetails/exportDetails 的 level 参数、exportStatistics、exportEditions 同步口径）由后端配套交付，前端按《漏洞视图接口文档（前端联调版）》联调。
