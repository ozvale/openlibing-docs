# vuln-repair-dashboard — 需求背景与验收标准

## 关联信息

| 项               | 内容                                                                                                                                 |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| 业务仓           | openlibing-web（apps/web-openlibing，cve 模块）                                                                                      |
| 开发分支         | `feat_vuln_repair`（UI 搭建与联调，cve 部分经 cve_vuln 分支合入 master：PR #961）；`fix_vuln_repair`（导出与体验修复，PR #962 在途） |
| 业务 Issue       | https://gitcode.com/openlibing/openlibing-vulnerability/issues/104                                                                   |
| 交付周期         | 2026-11-20 ~ 2026-11-30                                                                                                              |
| 姊妹 spec        | `2026-11-18-vuln-overview-redesign`（概览页重构）；`2026-11-27-vuln-repair-slo-warning-api-integration`（联调详细口径）              |
| 同需求线其他交付 | 漏洞修补作业工作台与 CVE 作业详情（PR #949 等，不在本 spec 范围）                                                                    |

## 背景

漏洞修补需求（业务 Issue openlibing-vulnerability#104）前端部分中，除漏洞修补作业工作台外，还要求在漏洞概览页新增「漏洞修补」页签，承载两个看板：

1. **漏洞修补 SLO 看板**：SLO 达成率分组柱状图 + 两级表头明细表 + 导出。
2. **漏洞修补预警看板**：分段式/累计式双模式切换的分组柱状图 + 明细表 + 导出。

交付策略为 UI 先行（mock 数据还原设计稿）→ 按《漏洞视图接口文档（前端联调版）》联调 → 补充导出与体验修复。联调的页面元素与接口对应关系、关键参数详见姊妹 spec `2026-11-27-vuln-repair-slo-warning-api-integration`，本 spec 只概要引用，不重复展开。

## 功能描述

### 做什么

1. **页签容器**：漏洞概览页新增「漏洞修补」页签容器（页签下筛选行 / 二级卡片页签 / 子面板），挂载 SLO 看板与预警看板两个子面板；修补与预警子页签激活时懒加载；运营看板入口隐藏修补页签；页签下划线收敛到页签区。
2. **SLO 看板**：分段切换器（整体分布；趋势图/按漏洞级别分布暂隐藏）、SLO 达成率分组柱状图（ECharts 双 y 轴、虚线网格、柱顶数值、axis 触发 tooltip、自定义 radio 图例行）、收起/展开明细折叠、两级表头明细表（项目列 fixed）、导出按钮。
3. **预警看板**：分段式/累计式双模式切换、分组柱状图、radio+色块图例（未勾选置灰）、可折叠两级表头明细表、导出按钮。
4. **联调**（详见 2026-11-27 spec）：SLO 看板接 `getSloFixEditionData`（树/维度双模式、防竞态序列号）；预警页接 `getSloWarningBucketData`（单月口径）与 `getStatisticsTable` 动态表头；明细抽屉补责任 SIG/责任人/是否达成 SLO 三列；等级枚举（Critical/High/Medium/Low/None）透传；预警导出 `exportWarningBucket`（模式化文件名 + 防重）。
5. **SLO 看板导出**（PR #962 在途）：明细表导出接入漏洞概览页状态分布导出接口 `/view/exportStatistics`（同步 xlsx 文件流），时间/项目参数与表格查询同口径；顶部未选项目时回退整棵树项目 ID；导出中按钮置灰防重，表格加载中导出置灰（exportTable 同步 return）；无项目可导出时提示「暂无可导出的项目数据」。
6. **明细抽屉对齐**（PR #962 在途）：漏洞修补下钻明细抽屉宽度对齐漏洞概览页抽屉（70% / 720~1100px）；预警下钻导出适配旧版 `/overview/exportDetails` 契约（detailTagType 命中预警标签时 type/projectId/product 必填，无 cveNum/issueState 筛选）。

### 不做什么

- 漏洞修补作业工作台与 CVE 作业详情页（转交/操作历史/流程阶段，另行交付）。
- 拆分维度行（version/repoLabel/team）的跨项目下钻（getDetails 必传单 projectId，等后端支持）。
- 例外决策、未达成原因列组（接口无数据，联调时已删除，字段就绪后恢复）。

## 验收标准

- [x] 漏洞概览页出现「漏洞修补」页签，含 SLO 看板与预警看板两个子面板，激活时懒加载；运营看板入口不展示修补页签。
- [x] SLO 看板布局/图表/明细表与设计稿一致；柱状图产品级汇总多类目自适应；明细表项目列固定。
- [x] 预警看板分段式/累计式切换正常，图表与表格口径统一结束月单月；表格按 bucket 数据推导两级表头。
- [x] 两看板联调数据正确（详见 2026-11-27 spec 的 8 条验收）。
- [x] SLO 看板导出下载 xlsx 正常，未选项目导出整树项目，加载中/导出中按钮置灰。
- [x] 预警下钻明细导出走旧版 /overview/exportDetails 契约；抽屉宽度与概览页一致（PR #962 在途验证）。

## 影响范围

- `apps/web-openlibing/src/views/cve/vulnRepair/`：`index.vue`（页签容器）、`RepairDetailDrawer.vue`、`sloDashboard/`（index.vue + chart.ts）、`warningDashboard/index.vue`
- `apps/web-openlibing/src/views/cve/vulnOverview/`：`api.ts`（共用接口层：getSloFixEditionData/getSloWarningBucketData/getStatisticsTable/exportWarningBucket/exportDetails/exportStatusDistTable）、`VulnTabBar.vue`
- `views/cve/vulnerabilityOverview.vue`（页签挂载）、`views/digitalOperation/vulnOperationDashboard/index.vue`（入口隐藏修补页签）
- `i18n/{en,zh}/cve.js`（vulnRepair.slo / warningDashboard 命名空间）
- 跨仓：openlibing-vulnerability /overview 契约

## 遗留联调项（接口就绪后处理）

- 预警表格 metricId 分段/累计两个枚举值待后端确认（当前占位 `sloWarningSegment` / `sloWarningCumulative`，集中在 warningDashboard/index.vue 的 WARNING_METRIC_ID 常量）。
- 致命/严重漏洞指标拆分暂共用 1~2 级（fixLevel12）数据，待后端拆分指标替换。
- 「是否达成 SLO」筛选的请求参数接口文档暂无定义，待后端补齐。
- SLO 看板拆分维度行（version/repoLabel/team）聚合多项目、getDetails 必传单 projectId，拆分行数字暂不可下钻，等后端支持跨项目明细后开放。
- 明细抽屉 severity None 档位最终后端取值待确认（当前前端预置 None 枚举）。
