# 代码仓运营指标与代码仓展示优化 — 实现任务

## 进度：0/18

## 后端（openlibing-coderepo）

- [ ] B1 在 `RepoOperationBranchVO` 新增 `metricUpdateTimes`（`Map<String, String>`），在 `RepoOperationServiceImpl#copyBranchVO` 复用已解析的 `metrics_snapshot_meta` 填充 7 个指标的 `updateTime`；无时间时返回 null。
- [ ] B2 在 `RepoOperationServiceImpl#branchList` 的 data 顶层新增 `serverTime`（`yyyy-MM-dd HH:mm:ss`，GMT+8），与 `syncTime` 并列。
- [ ] B3 在 `RepoOperationTagQueryDTO` 新增 `repoUrlLike`（`@Size(max = 255)`），并在 `sortField` 白名单增加 `repoUrl`。
- [ ] B4 在 `RepoOperationMapper.xml` 的 `tagFromWhereSql` 增加 `repoUrlLike` 条件（参数化 + `ESCAPE`），在 `queryTagPage` 增加 `repoUrl` 排序分支与稳定排序字段。
- [ ] B5 在 `RepoOperationServiceImpl#normalizeTagQuery` 增加 `repoUrlLike` 的 `SqlLikeUtil.escape` 处理。
- [ ] B6 补充 / 更新后端单测：`RepoOperationServiceImplTest`（metricUpdateTimes / serverTime）、`RepoOperationQueryDTOValidationTest`（repoUrlLike 长度、sortField=repoUrl）、`RepoOperationMapperXmlTest`（SQL 条件 / 排序）。
- [ ] B7 后端构建与相关单测通过（`mvn` 既有命令），检查既有 checkstyle / spotless 通过。

## 前端（openlibing-repos-web）

- [ ] F1 扩展 `src/utils/metricsValue.ts` 的 `isNotApplicable`，兼容数值 / 字符串 `-1` 与既有 `not_applicable` 标记；补单测。
- [ ] F2 在 `src/views/repoOperation/utils.ts` 新增 `formatRepoPath`、`parseMetricTime`、`formatMetricUpdateTime`、`metricUpdateTimeClass`，行为对齐管理页 `Branches.vue`。
- [ ] F3 `BranchUsageTable.vue`：读取 `data.serverTime`；7 个指标单元格展示「值 / 不适用 + 时钟图标 + 相对时间」；不适用时不渲染下钻链接；补充 `.metrics-cell` 等样式。
- [ ] F4 `BranchUsageTable.vue` / `RepoOperationCell.vue`：`repoUrl` 列展示 `formatRepoPath(row.repoUrl, row.repoName)`，链接仍指向 `row.repoUrl`，保留外链安全校验。
- [ ] F5 `TagUsageTable.vue`：代码仓列展示短路径；新增 `repoUrlLike` 筛选模型、查询入参、搜索分类「代码仓」；原「代码仓别名」筛选保留。
- [ ] F6 `tagColumns.ts`：「代码仓」列 prop 改为 `repoUrl`；`TAG_SORT_FIELD_BY_PROP` 增加 `repoUrl`；更新列集快照单测。
- [ ] F7 `src/api/repo/operation.ts`：补充 `metricUpdateTimes`、`serverTime`、`repoUrlLike` 类型。
- [ ] F8 更新 / 新增前端单测：`repoOperationUtils.test.ts` 覆盖 `formatRepoPath`、时间分档、`metricUpdateTimeClass`、Tag 列 / 排序映射；`isNotApplicable` 覆盖 `-1` / `-1.00` / 正常值。
- [ ] F9 前端验证：`pnpm type-check`、`pnpm test`、`pnpm lint`（或仓库既有脚本）通过。

## 联调与质量门禁

- [ ] V1 本地 / BETA 联调：含 `-1` 的分支显示「不适用」；7 个指标时间与管理页一致；仓库 / 分支 / Tag 三页签短路径；Tag 代码仓排序 / 筛选；既有下钻、分页、列设置回归。
- [ ] V2 增量行覆盖率 ≥ 80%；pre-commit 全部 Passed。
- [ ] V3 本地预检视多轮收敛（末轮新增意见 0）；设计覆盖度比对通过。
- [ ] V4 完成后更新 Issue / PR 描述一致性，并提交实现交付说明。
