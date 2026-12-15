# 开放 API 多选筛选与批量待处理告警查询 — 实现任务

## 进度: 7/7 complete

- [x] T1: 批量最新扫描待处理告警数 API — `POST /open/scan/scanLatest/pendingNum`；`RepoBranchReq` / `LatestScanPendingVO`；`TblScanMapper.findLatestScanByRepoAndBranch`（`ROW_NUMBER`，命中 `idx_scan_repo_branch_modified`）；Mongo `getPendingNumBatch` 单次聚合；按内部 API 设计约定不做鉴权（`797d49cd`、`55711482`、`a4cbf4a9`）
- [x] T2: `/open/scan/repos` 多选筛选 — `ScanCommunityReq` 改为 `platformList` / `repositoryList` / `branchList`（防御性拷贝）；服务层 `normalizeFilterValues` + `toLowercaseSet` 过滤；GET 旧单值参数经 `applyLegacySingleFilters` 回退（`3db9d5a7`、`edfec7c6`、`55711482`）
- [x] T3: `/open/scan/repos` POST JSON body 变体 — `getScanByCommunityByPost`，`userId` 保持查询参数，与 GET 共用服务逻辑（`b2c4de67`）
- [x] T4: 缓存与 Redis 指标适配 — 仅平台未传 / 单值且无仓库分支过滤时命中结果集缓存；`fillMetricsFromRedis` 社区总数 key 按 0 / 1 / 多平台布局并累加，per-scan key 固定按记录平台构建（`3db9d5a7`、`55711482`）
- [x] T5: `/open/person/repos` 多选筛选 + POST JSON body — `ScanCommunityDto.platformList` / `repositoryList`；PR 统计与列表按多选过滤；`getPersonScanByCommunityByPost`（`6e260658`）
- [x] T6: `/export/community/count` 多选筛选 — 参数重命名 + 旧单值回退，列表透传到 `exportCommunityCount`（`79511eff`）
- [x] T7: `manualAnalysis/batch` 角色门禁 — 必填 `userId`、可选 `projectId`，`verifyCommunityPermission`，`PermissionException` 按 code 返回（`dc4264dc`）
- [ ] T8（分支末端，另行跟踪）: `manualAnalysis/batch` objectId 归属一致性校验 — openlibing/openlibing-sca#425（`6a26fa0f`，open），详见 `task_design/manual-analysis-scope-guard/tasks.md`

## 验证记录

| 验证项                                                                                                                                            | 结果                                                                                 |
| ------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| `OpenScanControllerTest` / `OpenScanServiceImplTest` / `OpenPersonScanControllerTest` / `OpenPersonScanServiceImplTest` / `LicenseControllerTest` | 通过（#416 测试计划：单元测试补充 4 个测试文件约 +540 行）                           |
| 手动验证（GET 单值缓存命中 / POST 多选组合 / 导出范围）                                                                                           | #416 测试计划中未勾选，由前端联调覆盖                                                |
| CI（pre-commit + Build + license 扫描）                                                                                                           | #416 `ci-pipeline-passed`，标签 `ai-assisted` / `lgtm` / `approved`，2026-12-11 合入 |
| `LicenseControllerTest` / `LicenseServiceImplTest`（#425）                                                                                        | 51 个用例通过，pre-commit 通过（#425 测试计划）                                      |

## 交付记录

| 提交       | 说明                                                                                 | 所属 PR      |
| ---------- | ------------------------------------------------------------------------------------ | ------------ |
| `797d49cd` | feat(analysis): add batch latest scan pending alert query API                        | #416         |
| `3db9d5a7` | feat(analysis): support multi-select filters on /open/scan/repos                     | #416         |
| `b2c4de67` | feat(analysis): add POST JSON body variant for /open/scan/repos                      | #416         |
| `edfec7c6` | feat(analysis): rename multi-select fields to platformList/repositoryList/branchList | #416         |
| `6e260658` | feat(analysis): support multi-select platform/repository on /open/person/repos       | #416         |
| `79511eff` | feat(analysis): multi-select filters on /export/community/count                      | #416         |
| `55711482` | fix(analysis): address AI review findings on pendingNum and filters                  | #416         |
| `a4cbf4a9` | refactor(analysis): revert pendingNum auth per internal API design                   | #416         |
| `dc4264dc` | fix(license): enforce horizontal auth on manualAnalysis batch API                    | #416         |
| `6a26fa0f` | feat(license): block cross-project objectIds in batch manual analysis                | #425（open） |

- [openlibing/openlibing-sca#416](https://gitcode.com/openlibing/openlibing-sca/merge_requests/416)（合入提交 `cd4edb0a`，2026-12-11）
- [openlibing/openlibing-sca#425](https://gitcode.com/openlibing/openlibing-sca/merge_requests/425)（open，head `6a26fa0f`）
