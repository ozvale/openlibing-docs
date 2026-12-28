# vuln-repair-page-followup — 技术方案与影响范围

> 补记说明：本 design 依据业务 PR #1062（分支 `fix-vuln-repair-page`）实际合入代码提炼。

## 影响范围（10 个文件，+925 / -117）

| 文件                                                                      | 改动                                                                                                                          |
| ------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `apps/web-openlibing/src/views/cve/vulnerabilityOverview.vue`             | 主改动：全量/未到期列渲染与下钻、抽屉标题透传、页脚 syncRule 展示                                                             |
| `apps/web-openlibing/src/views/cve/vulnOverview/api.ts`                   | SLO 指标/状态分布映射（sloTotalCount/sloNotDueCount/achieved/syncRule）、明细与导出接口 detailTagType 传参                    |
| `apps/web-openlibing/src/views/cve/vulnOverview/types.ts`                 | `SloMetric`/`VulnStatusDistribution` 字段收敛：lastSyncTime+syncNote → syncRule；新增 achieved、sloTotalCount、sloNotDueCount |
| `apps/web-openlibing/src/views/cve/vulnOverview/SloDetailDrawer.vue`      | 社区/NVD 评分列、修补时长列、抽屉标题联动、detailTagType 请求参数                                                             |
| `apps/web-openlibing/src/views/cve/vulnRepair/sloDashboard/index.vue`     | SLO 看板全量/未到期列、下钻 detailTagType（'sloTotalCount'/'sloNotDueCount'）、表头提示与列宽                                 |
| `apps/web-openlibing/src/views/cve/vulnRepair/RepairDetailDrawer.vue`     | 同 SloDetailDrawer 的列与标题改动                                                                                             |
| `apps/web-openlibing/src/views/cve/vulnRepair/warningDashboard/index.vue` | 预警看板标题透传与文案                                                                                                        |
| `apps/web-openlibing/src/components/myTable.vue`                          | 带 tip 表头支持筛选图标并存、header-tip-row 垂直居中                                                                          |
| `apps/web-openlibing/src/i18n/zh/cve.js` / `en/cve.js`                    | 术语统一与新列文案                                                                                                            |

## 关键设计决策

1. **syncRule 单字段收敛**：后端直出完整同步说明文案（如「基于同步数据的实时查询」），前端删除 `lastSyncTime` + `syncNote` 括号拼接，`SloMetric`/`VulnStatusDistribution` 类型合并为单一 `syncRule: string`。
2. **达标判定优先级**：`achieved`（后端布尔，未舍入判定）优先；`achieved === undefined` 时退回 `achievedRate < target` 前端比较，保证后端字段缺失时页面仍可用。
3. **下钻枚举**：全量列 `detailTagType = 'sloTotalCount'`，未到期列 `detailTagType = 'sloNotDueCount'`（联调文档确认值）；点击条件与既有列一致（仅项目行且数字 > 0）。预警标签的下钻/导出走旧版 `/overview/exportDetails`（联调文档 §15）。
4. **抽屉标题机制**：触发入口透传 `drawerTitle`，抽屉侧 `drawerApi.setState({ title })` 覆盖 useVbenDrawer 默认标题；标题格式 `<表格名>（<列名>）明细`。状态分布下钻额外监听状态筛选变化联动刷新标题（单选/多选/全部三种拼法）。
5. **修补时长口径**：后端直出 `repairDurationDays`（Issue 关闭时间 − 创建时间，天），`null` 展示 `--`；前端不再自行计算（早期前端按天 1 位小数计算的方案已按联调结果替换）。
6. **myTable 表头改造**：带 `tip` 的列原走 `v-else` 分支导致筛选图标丢失；改为 tip 行内显式渲染 `filter-dropdown`（`label` 传空避免列头文本重复渲染），外层 `header-tip-row` 用 `inline-flex + align-items: center` 解决问号 el-icon 与筛选 iconfont 基线错位。
7. **字段缺失兜底**：`sloTotalCount`/`sloNotDueCount` 缺失按 0 展示（`?? 0`）；评分缺失展示 `--`，不引入新的错误态。

## 风险与兼容

- 后端未上线 `achieved`/`repairDurationDays`/`sloTotalCount` 字段的环境：页面降级为旧口径（achievedRate 比较 / `--` / 0），不阻塞渲染。
- myTable 为共享组件，tip+筛选并存逻辑通过 `v-if` 显式分支实现，原有无 tip 列走 `v-else` 分支不受影响。
