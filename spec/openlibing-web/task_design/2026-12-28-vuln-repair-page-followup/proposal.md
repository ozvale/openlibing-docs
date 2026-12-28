# vuln-repair-page-followup — 需求背景与验收标准

> 补记说明：本 spec 为业务 PR #1062（分支 `fix-vuln-repair-page`）的补记文档，内容依据该分支 cve 相关提交（`51a9c9c94` ~ `a897629d8`，共 11 个 commit）与代码差异提炼，供后续追溯。

## 关联信息

- 仓库：openlibing-web（前端）
- 分支：`fix-vuln-repair-page`
- 业务 PR：#1062
- 关联需求：漏洞概览 / 漏洞修补 SLO 看板 / 漏洞修补预警看板（V1.18 验收反馈）
- 相关 spec：[vulnerability-overview-slo-detail](../vulnerability-overview-slo-detail/proposal.md)、[2026-11-27-vuln-repair-slo-warning-api-integration](../2026-11-27-vuln-repair-slo-warning-api-integration/)、[2026-12-11-vuln-overview-contract-adaptation](../2026-12-11-vuln-overview-contract-adaptation/proposal.md)

## 需求背景

漏洞概览、漏洞修补 SLO 看板、漏洞修补预警看板三个页面上线后，在联调与 V1.18 验收过程中暴露出一批体验与口径问题：术语不统一、明细抽屉信息不足、全量/未到期漏洞数不可下钻、达标判定依赖前端舍入比较、更新时间展示口径冗余等。本需求集中解决这批验收缺口。

## 需求范围

1. **三页面术语统一**：「CVSS得分」→「CVSS评分」；「统计时间」→「Issue创建时间」；「漏洞修复」→「漏洞修补」。
2. **明细抽屉新增社区/NVD评分列**：SLO 明细抽屉增加 organizationScore（社区评分）与 nvdScore（NVD 评分）列，缺失展示 `--`。
3. **SLO 看板新增全量/未到期列**：漏洞概览与修补 SLO 看板新增「全量漏洞数」「SLO未到期漏洞数」列，附表头问号提示（统计口径说明）。
4. **SLO 图表卡片重构**：图例重构，指标增加 tooltip 说明。
5. **明细抽屉标题统一**：格式统一为 `<表格名>（<列名>）明细`，标题随触发入口联动透传（`drawerTitle`），状态分布下钻的标题随状态筛选变化联动刷新。
6. **达标判定消费后端 achieved 字段**：SLO 达标/颜色判定优先消费后端 `achieved` 布尔（未舍入判定），字段缺失时退回前端 `achievedRate < target` 比较，与概要/卡片口径统一。
7. **全量/未到期列支持下钻明细**：仅项目行且数字大于 0 时可点击，`detailTagType` 分别传 `sloTotalCount` / `sloNotDueCount`（按联调文档确认的枚举值），复用既有明细抽屉。
8. **更新时间展示口径收敛**：页脚更新时间统一展示后端直出的 `syncRule` 文案，移除前端 `syncTime` + `syncNote` 括号拼接逻辑。
9. **明细表格列调整**：移除「Issue修补开始时间」列；在「Issue关闭时间」列后新增「漏洞修补时长（天）」列，展示后端直出 `repairDurationDays`（未关闭展示 `--`），列头附计算口径问号提示（V1.18 §2.4.5）。
10. **表头样式修复**：myTable 带 tip 列支持问号提示与筛选图标并存，列名/问号/筛选图标同行垂直居中不换行；「严重程度」等列头及达成/未达成表头加宽防换行。

## 验收标准

- 三个页面上不再出现「CVSS得分」「统计时间」「漏洞修复」旧文案（旧版页面与明细页阶段名「CVE修复」不在本次范围）。
- SLO 明细抽屉可见社区/NVD 评分两列，无数据展示 `--`。
- 概览与 SLO 看板的全量/未到期列：项目行且数字 > 0 时鼠标可点击并打开明细抽屉，抽屉请求携带对应 `detailTagType`；非项目行或数字为 0 时不可点击。
- 抽屉标题随触发入口显示 `<表格名>（<列名>）明细`；状态分布下钻抽屉内切换状态筛选时标题同步刷新。
- 达标/未达标着色与概要卡片判定一致：后端返回 `achieved` 时以后端为准。
- 页脚更新时间仅展示 `syncRule` 内容，无括号拼接说明。
- 明细表无「Issue修补开始时间」列，新增「漏洞修补时长（天）」列且表头不换行。
- 带问号提示的表头列：列名、问号、筛选图标单行垂直居中对齐。
- ESLint、TypeScript 类型检查通过。
