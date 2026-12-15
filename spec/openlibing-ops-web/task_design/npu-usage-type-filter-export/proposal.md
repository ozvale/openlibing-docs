# Proposal — NPU 型号筛选与导出（npu-usage-type-filter-export）

- 业务仓：`openlibing-ops-web`
- 关联 Issue：https://gitcode.com/openlibing/openlibing-ops/issues/437
- 流程模式：Standard

## 背景与目标

NPU 使用率分析页（`/dashboard/npu-resource` → 使用率分析）目前只能按时间 / 项目 / 资源池筛选，且所有图表均无法导出。需要：

1. 卡数趋势、趋势分析、使用率热力图支持按 NPU 型号筛选
2. 使用率热力图下方新增「项目使用卡数」图，支持 NPU 型号筛选与导出
3. 卡数趋势支持导出
4. 下钻任务明细抽屉支持导出（`NPU使用率-切片排队任务明细` / `NPU使用率-切片运行任务明细` / `NPU使用率-申请机器记录` 三个 sheet）

## 方案要点

- 型号选项来源分两类：趋势图 / 卡数趋势 / 项目图没有机器维度，用 `GET /npu-usage/npu-types`（静态维表 `general_actual_value` 去重、全局候选集），视图挂载时拉取一次下发；使用率热力图自带 `servers[].npuModel`，型号候选直接由自身数据联动计算（零请求、必然有效）。
- 型号筛选放在各图表卡片标题栏内（与 `npu-heatmap-filters` 同风格，按钮展示「全部 / 单项 / N 项」摘要），四张图各自独立，不改动页面顶部全局筛选栏，避免让 KPI / 每日面板看起来也被型号筛选影响；热力图复用 `NpuHeatmapFilters`，把型号作为「资源池 / 代际 / NPU型号 / 机器 IP」的第 3 层。
- 趋势图 / 卡数趋势 / 项目图 / 导出把 `npuTypes` 透传给后端（`/common/chart`、`/common/chart/export`）；热力图接口本批未开放型号参数（代际 `generation` 仍只在热力图使用），故热力图仅在前端按 `servers[].npuModel` 本地过滤。
- 热力图下钻抽屉导出走 `/npu-usage/export-detail`，固定 3 个 sheet，不接收 `category` / 分页，暂不支持 `npuTypes`；抽屉的查询与导出共用同一套时间参数（按天时直接下发 `startDate` / `endDate`），前端不做时间补全，也不下发 `platform`。
- 导出控件统一用仓库既有 `base-btn`（`icon-export-o` + “导出”），不使用 `el-button`。
- 两个导出接口失败时返回 JSON 错误体（`40001` / `40002`），`utils/download-file.ts` 的 `exportFile` 统一识别 `Blob.type` 含 `json` 的响应并提示失败，避免把错误体当 xlsx 下载。

## 验收标准

- [ ] 卡数趋势、趋势分析、使用率热力图、项目使用卡数四张卡片标题栏内各有一个「NPU型号」筛选器（与 `npu-heatmap-filters` 同风格）；趋势 / 卡数 / 项目三张选项来自 `GET /npu-usage/npu-types`，热力图选项由自身机器数据的 `npuModel` 联动计算；四张图各自独立生效，不影响页面顶部全局筛选栏、KPI 与每日面板
- [ ] 卡数趋势「导出」（`base-btn`）：请求 `/common/chart/export`，`category=ops-npu-usage-card-trend`，沿用该图表当前筛选（含型号），下载 xlsx
- [ ] 新增「项目使用卡数」卡片（热力图下方）：`category=ops-npu-project-usage-trend`，多项目柱状图，Y 轴为占用卡数（张），支持 NPU 型号筛选与导出
- [ ] 使用率热力图区域内 NPU 型号筛选即时生效（本地按 `npuModel` 过滤），机器轴与热力数据同步收缩
- [ ] 任务明细抽屉「导出」（`base-btn`）：按当前抽屉上下文（时间 / 项目 / 资源池 / 机器IP / 流水线）请求 `/npu-usage/export-detail`，下载三 sheet xlsx；时间参数与查询完全一致（按天时为 `startDate` / `endDate`，不补 `00:00:00`），不额外下发 `platform`
- [ ] 导出失败时提示「导出失败！」，成功提示「导出成功！」并下载 xlsx；导出期间按钮 loading（`base-btn`）；后端以 JSON 错误体返回（`40001` / `40002`）时，`exportFile` 识别 `Blob.type` 含 `json`，提示「导出失败！」且不下载文件
- [ ] `npm run type-check`、受影响的 `vitest` 用例、`npm run build` 通过
