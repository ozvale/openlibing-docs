# Design — NPU 型号筛选与导出（npu-usage-type-filter-export）

## 影响范围

| 文件                                                                      | 变更                                                                                                                                                                                                                                                                                  |
| ------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/types/npu-resource.ts`                                               | `NpuUsageFilter` 新增 `npuTypes?: string[]`；`NpuFilterState` 新增 `type` 层级；`NpuHeatServerMeta.npuModel: string`（必填）；`NpuDetailExportReq` 定义为 `Omit<NpuSlotDetailReq, 'category' \| 'sortField' \| 'sortRule'>`（查询与导出共用基础参数，导出去掉 `category` / 排序字段） |
| `src/api/dashboard/common.ts`                                             | 新增 `exportCommonChart`：一行调用 `exportFile('/common/chart/export', ...)`（blob 响应由 `exportFile` 统一设置）                                                                                                                                                                     |
| `src/api/dashboard/npu-resource.ts`                                       | 新增 `getNpuUsageTypeList`（`GET /npu-usage/npu-types`）与 `exportNpuUsageDetail`（`POST /npu-usage/export-detail`，同样经 `exportFile`）                                                                                                                                             |
| `src/utils/download-file.ts`                                              | `exportFile` 负责 blob 请求与 JSON 错误体识别；文件下载复用既有 `downloadFile`                                                                                                                                                                                                        |
| `src/hooks/use-category-chart.ts`                                         | 新增 `exporting` 状态与 `exportChart()`：以 `category` + 当前筛选调用 `exportCommonChart`，回调复位 `exporting`                                                                                                                                                                       |
| `usage-analysis/components/npu-type-filter.vue`（新增）                   | 卡片标题栏内的紧凑型号筛选器（按钮展示「全部 / 单项 / N 项 / 无」摘要 + 弹层 chip 多选 + 全选 / 确定 / 重置，无候选时弹层显示「暂无可选项」），供趋势图 / 卡数趋势 / 项目图使用                                                                                                       |
| `usage-analysis/usage-analysis-view.vue`                                  | 挂载时拉取 `GET /npu-usage/npu-types` 得到型号可选项，作为 `npuModelOptions` 下发给三张趋势类图表（热力图不消费）                                                                                                                                                                     |
| `npu-resource/components/npu-heatmap-filters.vue`                         | 层级扩展为 `资源池 / 代际 / NPU型号 / 机器 IP`（型号在 IP 之前），`options` 增加 `typeOptions`                                                                                                                                                                                        |
| `npu-resource/utils.ts`                                                   | `reconcileHeatFilters` 返回 `typeOptions`（取代际筛选后机器的 `npuModel`），`filterServers` 纳入型号；`npuModel` 由服务端保证非空                                                                                                                                                     |
| `usage-analysis/components/usage-heatmap.vue`                             | 复用 `NpuHeatmapFilters`（`visible-levels: ['type','ip']`），型号候选由自身 `servers[].npuModel` 联动计算，请求不传 `npuTypes`                                                                                                                                                        |
| `npu-resource/components/npu-heatmap-panel.vue` / `project-heat-card.vue` | 本地筛选状态补 `type`（该两处 `visibleLevels` 不含型号，UI 不变）                                                                                                                                                                                                                     |
| `usage-analysis/components/usage-trend-chart.vue`                         | 标题栏内型号筛选（本地状态），随请求透传 `npuTypes`                                                                                                                                                                                                                                   |
| `usage-analysis/components/card-trend-chart.vue`                          | 标题栏内型号筛选 + `base-btn` 导出                                                                                                                                                                                                                                                    |
| `usage-analysis/components/project-usage-trend-chart.vue`（新增）         | 项目使用卡数柱状图（Y 轴 `占用卡数(张)`）+ 型号筛选 + `base-btn` 导出                                                                                                                                                                                                                 |
| `usage-analysis/components/task-drawer.vue`                               | 标题栏新增 `base-btn` 导出；`buildBaseReq()` 为查询与导出共用参数，查询仅多 `category`                                                                                                                                                                                                |
| `usage-analysis/utils.ts`                                                 | 新增 `buildProjectUsageTrendOption`（多项目柱状图），分类配色复用模块既有 `TREND_PALETTE`                                                                                                                                                                                             |

## 接口契约（取自接口文档）

- 图表分类：`ops-npu-usage-trend`、`ops-npu-usage-card-trend`、`ops-npu-project-usage-trend`
- 新增参数 `npuTypes: string[]`（别名 `npuType`，≤100，空 / 不传 = 全部）
- `GET /npu-usage/npu-types`：无参，返回型号字符串数组（全局候选集）
- `POST /common/chart/export`：与 `/common/chart` 同参，返回 xlsx；`category` 缺失 / 未知 → `40002`，参数错误 → `40001`；失败时返回 JSON 错误体而非损坏 xlsx（前端由 `exportFile` 按 `Blob.type` 含 `json` 识别）
- `POST /npu-usage/export-detail`：固定 3 sheet（`NPU使用率-切片排队任务明细` / `NPU使用率-切片运行任务明细` / `NPU使用率-申请机器记录`），不接收 `category` 与分页；支持 `serverIp` / `pipelineId`，时间沿用查询参数（`TimeReq` 在服务端互转日期与时间戳）
- 时间窗口 ≤72 小时；`isAllDay`：`0` 全部日期，`1` 仅工作日
- 热力图 `/npu-usage/heatmap` 本批未开放 `npuTypes`（`generation` 仍只在该接口使用）

## 关键决策

1. **型号选项来源（混合）**：热力图有机器维度，型号候选直接由自身 `servers[].npuModel` 现算（零请求、选项必然有效、与池 / 代际联动收缩），因此型号作为 `NpuHeatmapFilters` 的一个层级并入，不单独造组件；趋势图 / 卡数趋势 / 项目图没有机器维度，统一用文档 3.4 的 `GET /npu-usage/npu-types` 全局候选集，拉取失败时为空数组、不影响其他图表。两处候选集可能不一致，属于已接受的取舍。
2. **筛选位置与联动**：放在各图表卡片标题栏内（与页面既有 `npu-heatmap-filters` 风格一致），四张图各自维护本地选中值、互不联动；不改动 `usage-filter-bar`，避免 KPI / 每日面板被误导。趋势图 / 卡数趋势 / 项目图请求透传 `npuTypes`；热力图接口未开放该参数，故在 `filterServers` 中按 `npuModel` 前端过滤，并把「型号」层级放在「机器 IP」之前，使 IP 候选随型号收缩。
3. **导出逻辑收敛**：`utils/download-file.ts` 的 `exportFile(url, data, callback)` 负责 `http.download`（`responseType: 'blob'`）→ 识别 `Blob.type` 含 `json` 的错误体并提示失败（不落盘）→ `downloadFile` → 成功 / 失败提示 → `finally` 回调；`exportCommonChart` / `exportNpuUsageDetail` 只保留一行调用，图表侧 `exporting` 状态与参数组装由 `useCategoryChart().exportChart()` 统一，抽屉侧自行维护，不新增工具文件。
4. **抽屉导出参数与查询一致**：`buildBaseReq()` 同时服务 `buildDetailReq(category)` 与导出；导出 = 查询参数去掉 `category`（表格为前端本地排序 `local-sort`，请求不含排序字段）。当日下钻直接下发 `startDate` / `endDate`，不做 `00:00:00` / `23:59:59` 补全（`TimeReq` 服务端互转）；`resourcePoolIds` 取 `context.resourcePoolIds ?? filter.resourcePoolIds`；`pipelineId` 取 `dayParams.pipelineId`。`platform` 不下发。
5. **项目使用卡数图不做下钻**：需求仅要求筛选与导出。

## 风险与限制

- 型号列表（`/npu-usage/npu-types`）为全局候选集，不受时间 / 项目 / 资源池影响；筛选按 `general_actual_value` 精确匹配，需原样回传。
- 热力图接口未开放 `npuTypes`，型号筛选为纯前端过滤，机器轴与热力数据由前端收缩，请求量不变；热力图候选集与其余三图来源不同，可能出现选项不一致。
- 热力图机器 `npuModel` 由服务端保证非空，前端不保留「无型号机器」分支；若后端字段缺失，该机器会以空字符串进入型号候选集。
- `/npu-usage/export-detail` 暂不支持 `npuTypes`，抽屉导出不受型号筛选影响。
- `/common/chart` 对未知 `category`、窗口超 72h 仍返回 `500`（文档历史行为），导出接口才返回 `40002` / `40001`。
