# vuln-overview-contract-adaptation — 技术设计

> 补记说明：本 spec 为业务 PR #999（已合并）合入后补记，内容依据 PR 描述与变更文件提炼。

## 方案概述

纯前端对接新契约：明细列扩展直接映射 `types.ts` 新字段；`rowTree` 层级树形渲染；下钻 `projectId` 从行数据取值；导出参数裁剪仅改 `api.ts` 调用侧。

## 关键决策

| 决策                | 说明                                                                                                                                                      |
| ------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 树形渲染            | `getStatisticsTable` 返回 `rowTree` → el-table 树形（`row-key` + children）；概览页过滤掉「整体汇总」根行后以其子级为顶层；运营看板保留完整层级、默认收起 |
| CVSS 0 分与缺失区分 | 0 是有效分值正常展示；null/缺失显示 `--` 占位（与既有列口径一致）                                                                                         |
| 下钻传参            | 项目行自带 `projectId` 仅传当前项目；汇总行无 `projectId` 传全量项目口径（沿用旧参数）                                                                    |
| metricId 裁剪       | 后端新契约 `/view/exportDetails` 不再需要 `metricId`；概览页导出调用方传参不变                                                                            |
| 展示口径            | 概览概要仅未达成 SLO 指标（后端按需求下发）；运营看板隐藏发版分支/仓库标签/责任团队三类筛选                                                               |

## 涉及文件

| 文件                                          | 操作 | 说明                                                 |
| --------------------------------------------- | ---- | ---------------------------------------------------- |
| `views/cve/vulnerabilityOverview.vue`         | 修改 | 明细新列、rowTree 树形、下钻传参、概要口径、筛选隐藏 |
| `views/cve/vulnOverview/api.ts` / `types.ts`  | 修改 | 新契约字段映射与导出参数                             |
| `views/cve/vulnOverview/SloDetailDrawer.vue`  | 修改 | 明细抽屉新列                                         |
| `views/cve/vulnRepair/RepairDetailDrawer.vue` | 修改 | 明细抽屉新列与导出参数                               |
| `i18n/{zh,en}/cve.js`                         | 修改 | 新列头等词条                                         |

## 跨仓影响

依赖后端漏洞概览接口新契约（明细列、`rowTree`、导出参数）——见 openlibing-vulnerability Issue #120 / #113。
