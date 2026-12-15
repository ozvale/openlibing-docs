# 开放 API 多选筛选与批量待处理告警查询 — 需求提案

> 本文为合入后补录的 spec（补录日期 2026-12-15）。主体代码已通过 openlibing/openlibing-sca#416 合入 master；分支末端 1 个提交（openlibing/openlibing-sca#425，manualAnalysis/batch objectId 归属校验）仍在评审中，由 `task_design/manual-analysis-scope-guard/` 单独记录，本文只做摘要引用。

## 1. 需求背景

平台侧需要按「多个平台 / 多个仓库 / 多个分支」维度汇总社区扫描数据看板，但 openlibing-sca 的开放接口只支持单值筛选，且缺少批量查询「仓库+分支最新一次扫描待处理告警数」的能力：

- `GET /open/scan/repos`、`GET /open/person/repos`、`/export/community/count` 的 `platform` / `repository` / `branch` 均为单值参数，前端要汇总多个仓库只能逐个请求再自行合并，N 个仓库即 N 次请求，且指标缓存 key 只按单平台设计。
- 前端希望以 JSON body 传数组，GET 查询参数承载多选（重复参数 / 逗号分隔）在网关与客户端侧都容易丢参。
- 平台侧看板要展示「每个仓库分支最新一次扫描还有多少待处理告警」，此前没有对应接口，只能先查最新 scanId 再逐个 count。
- 附带缺口：`POST /license/manualAnalysis/batch` 没有任何服务端鉴权，任意用户可提交人工分析结论并回写 MySQL 分析表。

## 2. 需求目标

1. 三个社区数据接口的 `platform` / `repository` / `branch` 扩展为多选列表 `platformList` / `repositoryList` / `branchList`，维度内任一命中、维度间 AND、空白项忽略，并对旧版单值调用完全向后兼容。
2. `/open/scan/repos`、`/open/person/repos` 新增同路径 `POST` JSON body 变体，与 GET 共用服务逻辑与缓存行为。
3. 新增机机接口 `POST /open/scan/scanLatest/pendingNum`：批量返回每个「仓库+分支」最新一次扫描的 `scanId` 与待处理告警数。
4. `/license/manualAnalysis/batch` 增加与 `/export/community` 一致的横向鉴权门禁（角色校验）。

## 3. 功能描述

### 做什么

| #   | 能力                                           | 说明                                                                                                                                                                                                                               |
| --- | ---------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| F1  | `/open/scan/repos` 多选筛选                    | `ScanCommunityReq` 的 `platform` / `repository` / `branch` 改为 `platformList` / `repositoryList` / `branchList`（防御性拷贝，永不为 null）；GET 额外接收旧版单值参数 `platform` / `repository` / `branch`，多选未传或全空白时回退 |
| F2  | `/open/scan/repos` POST JSON body              | `getScanByCommunityByPost`：JSON body 为 `ScanCommunityReq`，`userId` 仍走查询参数；与 GET 共用 `openScanService.getScanByCommunity`                                                                                               |
| F3  | 缓存命中规则                                   | 平台未传或单值且仓库 / 分支未过滤时仍走结果集缓存（`getCachedOrFetchAndCache`）；多平台多选或带仓库 / 分支过滤时直接回源                                                                                                           |
| F4  | Redis 指标填充支持多平台                       | 开关为 N 时，社区告警总数 key 按请求形态选择：未指定平台 → 社区级 key；单平台 → 该平台 key；多平台 → 记录中实际出现的每个平台各一个 key 并累加；per-scan key 一律按记录自身平台构建                                                |
| F5  | `/open/person/repos` 多选筛选 + POST JSON body | `ScanCommunityDto` 新增 `platformList` / `repositoryList`；PR 扫描记录列表与统计按多选过滤；新增 `getPersonScanByCommunityByPost`                                                                                                  |
| F6  | `/export/community/count` 多选筛选             | 参数重命名为 `platformList` / `repositoryList` / `branchList`，旧版单值参数在列表缺省时包装为单元素列表；导出范围与查询口径一致                                                                                                    |
| F7  | 批量最新扫描待处理告警数 API                   | `POST /open/scan/scanLatest/pendingNum`，入参 `[{repoId, branch}]`，单次最多 500 对；SQL `ROW_NUMBER()` 取每对最新扫描，Mongo 单次聚合按 scanId 计数                                                                               |
| F8  | `manualAnalysis/batch` 角色门禁                | 新增必填 `userId`、可选 `projectId`，调用 `commonService.verifyCommunityPermission(userId, projectId)`；`PermissionException` 以其 code / message 返回失败                                                                         |

### 不做什么

- 不改既有单值调用的返回结构；不新增返回字段。
- `scanLatest/pendingNum` 为机机接口，不做鉴权（与 `/scanIssue/queryAll` 约定一致；初版加过鉴权，按内部 API 设计约定回退，`a4cbf4a9`）。
- 多选不做模糊匹配 / 正则，只做忽略大小写的精确命中。
- 不改前端；前端按灰度节奏切换到 POST JSON body。
- objectId 归属校验（防 project_manager 夹带他项目 objectId）不在本 PR 范围，见 `manual-analysis-scope-guard`。

## 4. 验收标准

| #     | 验收项                        | 预期结果                                                                                                                                                                   | 证据                                                                                                                                                                                                        |
| ----- | ----------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AC-1  | 维度内 OR、维度间 AND         | `platformList` / `repositoryList` / `branchList` 任一维度非空即按该维度过滤，多维度同时给出时取交集                                                                        | `getScanByCommunity_multiSelectPlatformFilterQueriesSourceDirectly`、`getScanByCommunity_multiSelectRepositoryAndBranchMatchAcrossDimensions`                                                               |
| AC-2  | 忽略大小写与空白项            | 平台 / 仓库 / 分支比较忽略大小写；列表中的空白项不参与过滤                                                                                                                 | `getScanByCommunity_blankFilterEntriesAreIgnored`                                                                                                                                                           |
| AC-3  | 旧版单值参数兼容              | 多选未传、空列表、全空白三种情况均回退旧单值参数；多选非空时忽略旧参数                                                                                                     | `testGetScanByCommunityLegacySingleParamsFallback`、`testGetScanByCommunityLegacyBlankListFallsBackToLegacySingle`、`testGetScanByCommunityLegacyParamsIgnoredWhenListProvided`                             |
| AC-4  | 缓存行为不变                  | 单平台请求仍命中结果缓存；多平台请求直接回源                                                                                                                               | `getScanByCommunity_singlePlatformStillUsesResultCache`、`getScanByCommunity_multiSelectPlatformFilterQueriesSourceDirectly`                                                                                |
| AC-5  | 多平台指标求和                | 开关为 N 时，多平台请求的 `totalCount` 为各命中平台社区告警总数之和；per-scan 指标按记录平台读取                                                                           | `getScanByCommunity_multiPlatformSumsCommunityTotalsPerPlatformInRedisMode`                                                                                                                                 |
| AC-6  | POST JSON body 等价           | `/open/scan/repos`、`/open/person/repos` 的 POST 变体与 GET 共用服务逻辑；`PermissionException` 以其 code 返回，其他异常返回 500                                           | `testGetScanByCommunityByPostSuccess`、`...ByPostException`、`testGetPersonScanByCommunityByPostSuccess`、`...ByPostException`                                                                              |
| AC-7  | `/open/person/repos` 多选     | 仓库多选同时作用于 PR 统计与列表；平台多选对列表二次过滤；多选优先于旧单值                                                                                                 | `testGetPersonScanByCommunity_MultiSelectRepositoryFilter`、`..._MultiSelectPlatformFilter`、`..._MultiSelectListTakesPriorityOverLegacySingle`、`..._AllBlankListFallsBackToLegacySingle`                  |
| AC-8  | 导出多选                      | `/export/community/count` 接受多选参数并回退旧单值；仓库 / 分支多选透传到导出查询                                                                                          | `testExportCommunityCountWithPlatformList`、`testExportCommunityCountLegacySingleParamsFallback`、`testExportCommunityCountWithRepositoryAndBranch`                                                         |
| AC-9  | 批量最新扫描查询              | 每个 `repoId+branch` 返回 `modified` 最新的一条扫描（并列按 id 兜底）；无扫描记录的组合不返回；`pendingNum` 为未屏蔽且未撤销（`reviewStatus != 40`）的告警数，无告警时为 0 | `getLatestScanPendingNum_fillsPendingNumPerScan`                                                                                                                                                            |
| AC-10 | 入参校验                      | 空输入返回空列表；`repoId` 为空或 `branch` 空白返回参数错误；超过 500 对整体拒绝；SQL 按 200 对分批                                                                        | `getLatestScanPendingNum_emptyOrAllNullInputSkipsQueries`、`..._invalidPairThrowsParamError`、`..._exceedsCapThrowsParamError`、`..._chunksSqlInBatches`、Controller 层 `testGetLatestScanPendingNum*` 3 例 |
| AC-11 | manualAnalysis/batch 角色门禁 | 不传 `userId` 返回参数错误；角色校验失败返回 `PermissionException` 的 code / message；通过后行为不变                                                                       | `testBatchManualAnalysisSuccess`、`testBatchManualAnalysisPermissionDenied`、`testBatchManualAnalysisWithProjectIdSuccess`                                                                                  |
| AC-12 | CI                            | pre-commit + Build + license 扫描通过                                                                                                                                      | #416 `ci-pipeline-passed`，标签 `ai-assisted` / `lgtm` / `approved`，2026-12-11 合入                                                                                                                        |

## 5. 影响范围

- **接口契约**（对外）：
  - `GET /open/scan/repos`：新增可选参数 `platformList` / `repositoryList` / `branchList`，原 `platform` / `repository` / `branch` 保留为兼容参数。
  - 新增 `POST /open/scan/repos`（JSON body `ScanCommunityReq`，`userId` 仍为查询参数）。
  - 新增 `POST /open/person/repos`（JSON body `ScanCommunityDto`，`userId` 仍为查询参数）；`ScanCommunityDto` 新增 `platformList` / `repositoryList`。
  - `/export/community/count`：筛选参数重命名为 `platformList` / `repositoryList` / `branchList`，旧参数兼容。
  - 新增 `POST /open/scan/scanLatest/pendingNum`。
  - `POST /license/manualAnalysis/batch`：新增必填 `userId`（**存量调用方不传将参数错误**）、可选 `projectId`。
- **数据库**：无 schema 变更；新增两条只读 SQL（`tbl_scan`、`repo_info`）。
- **缓存**：结果集缓存 key 布局不变；Redis 指标读取支持多平台 key 累加，写入侧（`PendingCountSchedule`）不变。

## 6. 关联信息

- 业务仓 / 分支：`qq_39751731/openlibing-sca` `ms_platform` → `openlibing/openlibing-sca` `master`
- 代码区间：`e25ce315`（!408 合入点）.. `6a26fa0f`，共 10 个提交；其中 #416 为 9 个提交（`797d49cd`..`dc4264dc`，+1482 / -128，17 个文件），#425 为 1 个提交（`6a26fa0f`，+322，9 个文件）
- 交付 PR：
  - [openlibing/openlibing-sca#416](https://gitcode.com/openlibing/openlibing-sca/merge_requests/416) `feat(analysis): multi-select filters and batch pending alert query API`（2026-12-11 合入，合入提交 `cd4edb0a`）
  - [openlibing/openlibing-sca#425](https://gitcode.com/openlibing/openlibing-sca/merge_requests/425) `fix(license): block cross-project objectIds in batch manual analysis`（open，详见 `task_design/manual-analysis-scope-guard/`）
- 关联 Issue：openlibing/openlibing-sca#183（#416 声明 `Fixes #183`；该 Issue 为综合需求「多仓扫描、平台扩展、扫描稳定性、屏蔽规则项目级化」，当前仍 open）
- 相关 spec：`task_design/version-scan-cache-switch-metrics-agg/`（结果集缓存与指标聚合开关的既有设计，本文沿用其 key 布局）。
