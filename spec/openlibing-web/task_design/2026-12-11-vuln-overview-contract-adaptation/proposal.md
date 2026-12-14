# vuln-overview-contract-adaptation — 需求背景与验收标准

> 补记说明：本 spec 为业务 PR #999（已合并）合入主仓 master 后补记，内容依据 PR 描述提炼，供后续追溯。

## 关联信息

| 项         | 内容                                                                                                                                    |
| ---------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| 业务仓     | openlibing-web（apps/web-openlibing，cve 模块）                                                                                         |
| 开发分支   | fix-vuln-overview（基于主仓 master）                                                                                                    |
| 业务 Issue | https://gitcode.com/openlibing/openlibing-vulnerability/issues/120 、https://gitcode.com/openlibing/openlibing-vulnerability/issues/113 |
| 业务 PR    | [openlibing/openlibing-web#999](https://gitcode.com/openlibing/openlibing-web/merge_requests/999)（已合并，2026-12-11）                 |
| 姊妹 spec  | 2026-11-18-vuln-overview-redesign                                                                                                       |

## 背景

漏洞概览需求优化后，后端下发了新版明细/统计接口契约（明细列扩展、统计表层级树、下钻参数口径、导出参数裁剪）。本变更使漏洞概览页与漏洞修补/预警看板明细抽屉完成对接。

## 功能描述

1. **明细表新增「CVSS 得分」「Issue 关闭时间」两列**：概览页与漏洞修补/预警看板明细抽屉共用数据层；0 分正常展示、缺失显示占位。
2. **状态分布表层级树形渲染**：按 `getStatisticsTable` 返回的 `rowTree` 渲染；概览页隐藏「整体汇总」行、直接展示其子级并保留更深层级；运营看板按完整层级渲染且默认收起。
3. **项目行下钻传参口径**：状态分布项目行下钻明细/导出仅传当前点击项目 ID（行数据自带 `projectId`）；整体汇总行仍传全量项目口径。
4. **导出参数裁剪**：修补看板明细导出（`/view/exportDetails`）不再传 `metricId`；概览页导出与其余调用方传参不变。
5. **展示口径调整**：概览概要仅展示未达成的 SLO 指标；运营看板隐藏发版分支/仓库标签/责任团队筛选。

## 验收标准（随 PR #999 已验证）

- [x] ESLint 7 个文件 0 error（pre-commit 全通过）
- [x] 本地联调：状态分布树形展示、项目行下钻传参、明细新增两列、导出参数逐一核对

## 影响范围

- `apps/web-openlibing/src/views/cve/vulnerabilityOverview.vue`
- `apps/web-openlibing/src/views/cve/vulnOverview/`：`api.ts`、`types.ts`、`SloDetailDrawer.vue`
- `apps/web-openlibing/src/views/cve/vulnRepair/RepairDetailDrawer.vue`
- `apps/web-openlibing/src/i18n/{zh,en}/cve.js`
