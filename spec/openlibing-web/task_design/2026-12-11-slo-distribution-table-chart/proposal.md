# slo-distribution-table-chart — 需求背景与验收标准

## 关联信息

| 项         | 内容                                                                                                                                                                  |
| ---------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 业务仓     | openlibing-web（apps/web-openlibing，cve 模块）                                                                                                                       |
| 开发分支   | `feat-slo-distribution-table-chart`（基于主仓 master 96d0259c1 新建）                                                                                                 |
| 业务 Issue | https://gitcode.com/openlibing/openlibing-vulnerability/issues/120                                                                                                    |
| 业务 PR    | openlibing/openlibing-web#1009                                                                                                                                        |
| 设计稿     | Figma「openLiBing新增功能设计汇总」node-id=2105-40115（整体分布1；子节点 chart-plot-section #2181-25137、comp-warn-cumulative #2181-25149、hover 指标卡 #2181-25185） |
| 姊妹 spec  | `2026-11-20-vuln-repair-dashboard`（SLO/预警看板首建，Task 5 含联调口径记录）                                                                                         |

## 背景

SLO 看板「整体分布」图表当前为 ECharts 分组柱状 + 达成率折线（双 y 轴 + radio 图例）。新视觉稿将其重构为**表格式横向条形图**：图表卡片自带头部行（浅蓝底，含"项目"列标、标题、右侧三项图例），每个产品一行、三条横向色条（SLO 到期/达成/未达成）带数值与百分比标注，底部为按数据自适应刻度的虚线网格轴。

## 功能描述

### 做什么

1. **图表卡片重构**：1px `#E9EEF5` 边框圆角 4；头部行高 34、背景 `#BED8F9`（顶部圆角 3），左侧"项目"列标（12px `#575D6C`）、中部标题（11.5px `#575D6C`；初版按设计稿「未到期版本漏洞按时间累计分布」，2026-12-14 验收按用户确认改为「SLO到期与达成漏洞分布（个）」）、右侧三项图例（10×10 色块 + 11.5px 文字，色块 `#BED8F9`/`#41CF79`/`#F5485F`，文案复用明细表列头）。
2. **绘图区**：产品名（13px `#191919`，左列垂直居中）+ 每产品三条横向条（高 18、圆角 4、间距 10）：
   - SLO 到期 `#BED8F9`，条后数值（12px `#575D6C`）
   - SLO 达成 `#41CF79`，条后数值（12px/600 `#191919`）+ 全角括号达成率（10px `#575D6C`）
   - SLO 未达成 `#F5485F`，条后数值（11.5px/600 `#F5485F`）+ 全角括号占比（10px `#575D6C`）
3. **刻度轴**：底部标签（Inter 10.5px `#86909C`，`0/50k/100k...` k 缩写），轴最大值按数据 nice 取整（约 7 段，8840aca60 修正除数 6→7）；竖向 3,3 虚线网格 `#E9EEF5`，0 处实线（y 轴线）。
4. **数据**：沿用 `getSloFixEditionData` 树模式顶级行，新增消费 `unachievedCount`、`achievedRate` 字段；达成率百分比 = 接口 `achievedRate`，未达成占比 = 100 − 达成率，null 不显示百分比。
5. **清理**：删除 `chart.ts`（buildSloRateBarOption 唯一调用方即本看板）、`my-echart` 依赖引用、radio 图例交互（legendVisible/showLabels/toggleLegend）、原「整体分布」副标题。

### 后续增补（PR #1009 验收阶段）

1. **hover 指标卡**（设计稿 #2181-25185）：整行悬浮触发、跟随鼠标（右下 12/16px 偏移，右缘翻转）；内容为项目名 + SLO到期/达成/未达成三行指标（含占比括号）+ SLO达成率（基线 90%，达标绿/未达标红语义色）+ 漏洞修补平均时长（`{n}天`）。
2. **0 值条形**：数值为 0 的条形不再渲染数值标签（条宽本就为 0），指标卡中仍完整显示 0 值数据；接口缺数据（null）仍显示 `--` 占位。
3. **标题文案**：改为「SLO到期与达成漏洞分布（个）」（en: SLO Expired & Achieved Vulnerability Distribution (count)）。

### 不做什么

- 分段切换器保持仅「整体分布」1 项（趋势图/按漏洞级别分布仍隐藏——用户确认保持既有产品决策）。
- 明细表、导出、下钻抽屉、筛选链路不动。
- 接口与请求参数不动。

## 验收标准（2026-12-14 用户页面验收 + prettier/eslint/vue-tsc 通过）

- [x] 图表视觉与设计稿一致（头部/图例/三色条/数值与百分比标注/虚线网格/刻度标签）
- [x] 刻度轴随数据自适应（如最大 314,811 → 0~350k、50k 步进 8 个标签）
- [x] 百分比口径：达成率=接口 `achievedRate`；未达成占比=100−达成率；null 时条仍渲染（宽 0）且不显示百分比
- [x] 空数据展示暂无数据空态
- [x] hover 指标卡：整行触发、跟随鼠标、右缘/底缘自动翻转；筛选刷新后数据自动跟随；达成率按基线 90% 语义着色
- [x] 0 值条形无数值标签，指标卡仍显示 0；null 仍显示 `--`
- [x] 标题显示「SLO到期与达成漏洞分布（个）」
- [x] 原 ECharts 实现、radio 图例、`chart.ts` 完全移除，无残留引用；构建与 lint 通过

已接受风险：数据恰为刻度整数倍时数值标注溢出网格区右侧内边距（出现概率低、视觉可接受，暂不处理，详见 design.md「风险 & 缓解」）。

> PR #1009 检视修复（网格线 name-col 对齐、nice 除数 6→7、底缘翻转、行 key 改用 row.id）随 commit 8840aca60 交付。

## 影响范围

- `apps/web-openlibing/src/views/cve/vulnRepair/sloDashboard/`：`index.vue`（重构 + hover 指标卡）、`chart.ts`（删除）
- `apps/web-openlibing/src/i18n/{zh,en}/cve.js`：`vulnRepair.slo` 命名空间新增 `chartTitle`、`tipSloRate`、`tipAvgFixDays`、`tipDaysValue`
