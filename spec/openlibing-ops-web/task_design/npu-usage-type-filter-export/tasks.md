# Tasks — NPU 型号筛选与导出（npu-usage-type-filter-export）

- [x] 类型：`NpuUsageFilter` 增加 `npuTypes`；`NpuFilterState` 增加 `type`；`NpuDetailExportReq` = `NpuSlotDetailReq` 去掉 `category` / 排序字段
- [x] API：新增 `getNpuUsageTypeList`（`GET /npu-usage/npu-types`）
- [x] API：新增 `exportCommonChart`（`/common/chart/export`）
- [x] API：新增 `exportNpuUsageDetail`（`/npu-usage/export-detail`）
- [x] 导出逻辑收敛到 `download-file.ts` 的 `exportFile`（`exportCommonChart` / `exportNpuUsageDetail` 一行调用）
- [x] 导出识别 JSON 错误体（`Blob.type` 含 `json`）时提示失败、不下载
- [x] 新增 `npu-type-filter.vue`：卡片标题栏内紧凑型号筛选器（按钮摘要 + 弹层 chip 多选 + 全选 / 确定 / 重置），供三张趋势类图表使用
- [x] 视图：挂载时拉取型号列表作为可选项下发三张趋势类图表，挂载项目使用卡数图
- [x] `NpuHeatmapFilters` 扩展「NPU型号」层级；`reconcileHeatFilters` 输出 `typeOptions`、`filterServers` 纳入型号
- [x] 热力图：直接复用 `NpuHeatmapFilters`（`['type','ip']`），型号候选由自身 `servers` 联动计算，请求不传 `npuTypes`
- [x] 卡数趋势：标题栏型号筛选 + `base-btn` 导出
- [x] 新增组件 `project-usage-trend-chart.vue`（项目使用卡数 + 型号筛选 + 导出）
- [x] 任务明细抽屉：标题栏 `base-btn` 导出；`buildBaseReq()` 与查询共用参数（按天直接发 `startDate` / `endDate`），不下发 `platform`
- [x] 测试：`buildProjectUsageTrendOption`、`exportCommonChart`（成功 / JSON 错误体 / 请求失败）、`getNpuUsageTypeList`、`exportNpuUsageDetail`、型号维度 3 例、抽屉导出参数 1 例
- [x] 验证：`npx vitest run`（116 文件 / 1280 用例通过）、`npm run type-check`、`npx eslint`（改动文件）、`npm run build`
- [ ] 用户自测确认
- [ ] 业务 Issue 关联 + 业务 PR（打 `ai-assisted` 标签）
- [ ] docs PR 归档（本目录）
