# warning-dashboard-charts-and-hover — 需求背景与验收标准

## 关联信息

| 项         | 内容                                                                                                                                                  |
| ---------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| 业务仓     | openlibing-web（apps/web-openlibing，cve 模块）                                                                                                       |
| 开发分支   | feat-slo-distribution-table-chart（与 SLO 图表 spec 同分支交付）                                                                                      |
| 业务 Issue | https://gitcode.com/openlibing/openlibing-vulnerability/issues/120                                                                                    |
| 业务 PR    | [openlibing/openlibing-web#1009](https://gitcode.com/openlibing/openlibing-web/merge_requests/1009)                                                   |
| 设计稿     | Figma「openLiBing新增功能设计汇总」node-id=2181-25677（分段式图表）、2181-26172（累计式图表）、2178-16820（分段式 hover）、2201-15801（累计式 hover） |
| 姊妹 spec  | 2026-11-20-vuln-repair-dashboard、2026-12-11-slo-distribution-table-chart                                                                             |

## 背景

漏洞修补预警看板图表原为 ECharts 实现。新视觉稿将分段式/累计式两种口径重构为**纯 HTML/CSS 表格式条形图卡片**，并要求补充鼠标悬浮提示卡、高亮当前鼠标所在区间。验收阶段发现图表接口时间参数未跟随顶部统计时间筛选联动（旧口径锁死为结束月单月），一并修复。

## 功能描述

### 做什么

1. **分段式图表**（#2181-25677）：卡片头（项目列标 + 标题 + 5 桶图例）；单行堆叠条——桶宽按桶值占比分配、桶色为 ≤15天 `#F5485F` / 16-30天 `#FFA034` / 31-60天 `#FADB14` / 61-90天 `#4E99EF` / >90天 `#BED8F9`；桶内标签；自适应刻度虚线轴。
2. **累计式图表**（#2181-26172）：五行雪球条（≤15天 → >90天 各时限窗口一行），每行 = 前期结转段（`#DCDFE6`）+ 本窗口新增段（当前桶色）+ 总数 + 较上一窗口增量标注；首窗口标「起始窗口」。
3. **网格线层级**：虚线网格置于条形下层（用户验收反馈修正）。
4. **时间参数联动修复**：删除 `singleMonthRange`（旧联调口径把时间锁为结束月单月），分桶查询/导出/下钻抽屉三处统一直传顶部筛选的 `startTime`/`endTime`，与 sloDashboard 口径一致。
5. **分段式 hover 提示卡**（#2178-16820）：段级 mouseenter 触发、跟随鼠标；内容为项目名 + 待修补总数 + 5 桶行（数值 + 占比），当前 hover 桶整行高亮 `#F1F7FE`。
6. **累计式 hover 提示卡**（#2201-15801）：整行触发；内容为项目名（窗口名）+ 截至该窗口累计待修补（蓝色 `#006BE6` 强调 + 占比）+ 前期已累计（结转色块）+ 本区间新增（当前桶色块）。
7. **收起明细样式**：随卡片视觉重构一并更新。

### 不做什么

- 明细表、下钻抽屉结构不动（仅时间参数透传口径修正）。
- sloDashboard 不动（见姊妹 spec 2026-12-11-slo-distribution-table-chart）。

## 验收标准（2026-12-14 用户页面验收 + prettier/eslint/vue-tsc 通过）

- [x] 分段式/累计式视觉与设计稿一致（桶色、宽度占比、标签、刻度轴、收起明细样式）
- [x] 网格虚线在条形下层
- [x] 顶部统计时间筛选变化时分桶查询/导出/下钻参数随之变化
- [x] 两种 hover 提示卡跟随鼠标、右缘翻转、当前区间高亮；筛选刷新后数据自动跟随
- [x] prettier/eslint/vue-tsc 通过；`chart.ts` 删除后无残留引用

待后端确认：跨月时间区间的分桶返回口径（直传 `startTime`/`endTime` 后返回是否跨月快照累加，见 design.md「风险 & 缓解」，尚未闭环）。

> PR #1009 检视修复（`exportWarning` 补 `.catch` 兜底、导出文件名 i18n 化、刻度除数 6→7 与 SLO 看板同步）随 commit 8840aca60 交付。

## 影响范围

- `apps/web-openlibing/src/views/cve/vulnRepair/warningDashboard/`：`index.vue`（图表重构 + hover 提示 + 时间参数直传）、`chart.ts`（删除，逻辑并入 index.vue）
- `apps/web-openlibing/src/i18n/{zh,en}/cve.js`：`vulnRepair.warningDashboard` 命名空间新增 hover/图例词条
