# vuln-overview-redesign — 需求背景与验收标准

## 关联信息

| 项            | 内容                                                                                    |
| ------------- | --------------------------------------------------------------------------------------- |
| 业务仓        | openlibing-web（apps/web-openlibing，cve 模块）                                         |
| 开发分支      | `feat-vuln-operation-dashboard`（已合入 master：PR #929，squash 合入提交 6c277846d）    |
| 补充修复      | `fix_vuln_repair` 分支 0dcbf9b41（SLO 达成率 100% 口径），随 PR #962 在途交付           |
| 交付周期      | 2026-11-18 ~ 2026-11-30                                                                 |
| 前置 spec     | `vulnerability-overview-slo-detail`（旧版漏洞概览页 + SLO 明细下钻，PR #860）           |
| 同期姊妹 spec | `2026-11-20-vuln-repair-dashboard`（漏洞修补页 SLO/预警看板，同一需求线的修补页签部分） |

## 背景

旧版漏洞概览页（`vulnerabilityOverview.vue`）为 vulnerability-overview-slo-detail 需求交付的版本，布局与视觉和最新 Figma 设计稿差距较大；同时管理层需要在「工程能力运营」下获得统一的漏洞运营视角。本期两项诉求合并交付：

1. 按新 Figma 设计稿**整体重构漏洞概览页**（筛选栏、概要卡、图表卡、状态分布表格、明细抽屉交互）。
2. 新增「漏洞运营看板」**菜单入口**，薄包装页复用新版概览页，支持与漏洞视图入口差异化的项目筛选数据源与展示口径。

交付过程中后端同步切换到 `/overview/view` 新契约（getStatistics / getStatisticsTable / exportStatistics / getDetails / exportDetails），前端按新契约联调并对齐导出口径。

## 功能描述

### 做什么

1. **菜单与入口**：工程能力运营下新增「漏洞运营看板」菜单（`/apps/vulnOperationDashboard`，auth=`loophole_view:query`）；`vulnOperationDashboard/index.vue` 薄包装页复用概览页，通过新增可选 `projectTreeLoader` prop 差异化项目筛选数据源（默认行为不变）；运营看板入口隐藏社区名/当前空间元信息，CSS 变量校正无版本切换行的撑高偏移。
2. **概览页 Figma 重构**：恢复筛选栏、概要卡、图表卡、指标工具栏样式；页签栏收敛为概览单页签；高危指标拆分为「致命 / 严重」两卡（后端拆分指标就绪前暂共用 level-12 数据）；新增漏洞状态分布表格，卡片 / pill / 表格点击联动。
3. **状态分布下钻**：状态分布表格数字可点击打开明细抽屉——总数列下钻全部漏洞，状态列（已修复/修复中/已拒绝/其他）按匹配 issueState 预过滤并回填抽屉头部筛选。
4. **/view 契约切换**：概览接口切换到 `/overview/view` 新契约；`getDetails` 双模式（状态分布下钻走新契约，其余场景暂保留旧契约）。
5. **等级筛选透传**：`/view/getDetails`、`/view/exportDetails` 新增 level 参数（OR 匹配，空/空数组不筛选），导出与列表查询等级口径对齐（`buildLevelParam` 统一透传）。
6. **导出**：主表导出走 `exportEditions` 同步文件流（曾短暂切全局导出中心，因后端仍为同步接口于 11-26 撤销恢复）；抽屉导出切换 `/view/exportDetails`，metricId 按状态分布/安全通告/等级分组映射，导出中按钮置灰防重。
7. **展示口径细节**：明细严重程度 None 归一为「无」标签（背景 #86909c）；等级文案统一为致命/高危/中危/低危；无漏洞且无未达标时 SLO 达成率按 100% 展示（`sloDisplayRate` 归一化，环形图与概要卡统一口径，随 PR #962 在途）。

### 不做什么

- 漏洞修补页签及 SLO/预警看板（见姊妹 spec `2026-11-20-vuln-repair-dashboard`）。
- 致命/严重指标的真实后端拆分（拆分指标就绪前共用 level-12 数据）。
- 导出的 version 参数（待后端支持后联调）。
- 产品行下钻导出兜底守卫（评审结论：场景不可达，不加）。

## 验收标准

- [x] 工程能力运营下可见「漏洞运营看板」菜单，进入后为新版概览页；项目筛选数据源与漏洞视图入口相互独立。
- [x] 概览页布局/样式与 Figma 设计稿一致：筛选栏、概要卡、图表卡、致命/严重拆分卡、状态分布表格。
- [x] 状态分布表格数字点击打开明细抽屉，状态列下钻带 issueState 预过滤并回填头部筛选。
- [x] 概览统计/表格/导出接口走 /view 新契约；明细与导出 level 筛选与列表口径一致。
- [x] 主表导出 exportEditions 同步下载文件流；抽屉导出走 /view/exportDetails 且防重复点击。
- [x] severity None 显示「无」标签；filterDropdown 关闭面板未确认时勾选态回填 initChecked。
- [x] 无漏洞且无未达标时 SLO 达成率展示 100% 而非后端除零的 0%（PR #962 在途验证）。

## 影响范围

- `apps/web-openlibing/src/views/cve/`：`vulnerabilityOverview.vue`、`vulnOverview/`（SloDetailDrawer、VulnTabBar、api、chart、types）、`cveHome.vue`
- `apps/web-openlibing/src/views/digitalOperation/vulnOperationDashboard/index.vue`（新增）
- `apps/web-openlibing/src/router/routes/modules/menu.ts`、`src/i18n/{en,zh}/cve.js`
- 公共组件：`components/filterDropdown.vue`（新增 initChecked prop）、`components/myTable.vue`
- 跨仓：openlibing-vulnerability 后端 /overview/view 契约（level 参数、exportEditions 同步口径）

## 遗留项

- 致命/严重漏洞指标拆分暂共用 1~2 级（fixLevel12）数据，待后端拆分指标就绪后替换。
- 导出 version 参数待后端加字段后联调。
- 运营看板入口 vs 漏洞视图入口的项目树数据源差异需持续维护（projectTreeLoader prop）。
