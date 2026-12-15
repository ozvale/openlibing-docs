# 开放 API 多选筛选与批量待处理告警查询 — 技术设计

## 1. 方案概述

在**不改变既有单值调用行为**的前提下，把三个社区数据接口的筛选维度从单值扩展为列表：请求对象新增 `*List` 字段并在 Controller 入口做「多选优先、旧单值回退」归一化；服务层按维度做忽略大小写的集合命中过滤（维度内 OR、维度间 AND）；结果集缓存只在缓存 key 能表达的形态（平台未传 / 单值且无仓库分支过滤）下命中，其余直接回源；Redis 指标读取改为按记录平台构建 per-scan key、多平台时社区总数 key 逐平台累加。另新增机机接口 `scanLatest/pendingNum`，用窗口函数一次取回多个「仓库+分支」的最新扫描，再用一次 Mongo 聚合批量计数。

```text
GET  /open/scan/repos          legacy platform/repository/branch ─┐
POST /open/scan/repos  (JSON)  platformList/repositoryList/branchList ─┴─► applyLegacySingleFilters / resolveFilterOrLegacy
                                                                        │
                                             OpenScanServiceImpl.getScanByCommunity
                                                                        │
                              ┌─────────────────────────────────────────┴──────────────────────────────┐
                              │ platforms.size() <= 1 && repositories/branches 为空                       │ 其余形态
                              ▼                                                                        ▼
                 getCachedOrFetchAndCache（结果集缓存）                                   getScanByCommunityJsonObject（回源 + 多选过滤）
                              │                                                                        │
                              └──────────────────────► getScanByCommunity(list, community, platforms) ◄──────┘
                                                                 │
                                                                 ├─ 开关 Y：fillMetricsFromMongo
                                                                 └─ 开关 N：fillMetricsFromRedis
                                                                      ├─ 社区总数 key：0/1/多平台 三种布局
                                                                      └─ per-scan key：scanId_<记录平台>_<指标>

GET  /open/person/repos        ScanCommunityDto.platformList / repositoryList（回退 platform / repository）
POST /open/person/repos (JSON) ─► OpenPersonScanServiceImpl.getPersonScanByCommunity（PR 统计 + 列表多选过滤）

/export/community/count        platformList/... + legacy ─► exportCommunityCount ─► 复用 getScanByCommunity

POST /open/scan/scanLatest/pendingNum
      List<RepoBranchReq> ─► 校验（≤500、repoId/branch 合法） ─► 每 200 对一批 findLatestScanByRepoAndBranch（ROW_NUMBER）
                             ─► getPendingNumBatch（Mongo match + group by scanId） ─► List<LatestScanPendingVO>

POST /license/manualAnalysis/batch
      userId(必填) + projectId(可选) ─► verifyCommunityPermission ─► [verifyAnalysisItemsInProject（#425）] ─► batchManualAnalysis
```

## 2. 架构决策

| #   | 决策                                                                                                                | 原因                                                                                                                                       |
| --- | ------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| D1  | 请求对象字段重命名为 `platformList` / `repositoryList` / `branchList`（`edfec7c6`），旧单值参数在 Controller 层回退 | 列表与单值同名会在 Spring 绑定時产生歧义；明确命名便于前端理解多选语义，同时保证存量 GET 调用零改动                                        |
| D2  | 归一化规则统一为「过滤空白项 + trim，非空取多选，否则回退旧单值」                                                   | 前端透传 `platform=` 时 Spring 会绑定为含空串的列表；若不先过滤空白项，全空白多选会静默吞掉旧单值回退，破坏兼容承诺                        |
| D3  | 筛选在服务层内存完成（`toLowercaseSet` + `contains`），不下推 SQL                                                   | `getScanByCommunity` 本就先取社区全量扫描记录再做平台过滤；多选只是把 `equalsIgnoreCase` 换成集合命中，避免改动既有 SQL 与索引             |
| D4  | 结果集缓存只在「平台未传 / 单值且仓库 / 分支为空」时命中                                                            | 缓存 key 为 `community_repositoryType_platform`，只能表达单平台；多平台或仓库 / 分支过滤无法用现有 key 表达，强行缓存会产生 key 爆炸       |
| D5  | Redis 指标：社区总数 key 按请求形态选 0 / 1 / 多平台布局，per-scan key 固定按记录自身平台                           | `PendingCountSchedule.processScanIdWithPlatform` 写入形态是 `scanId_<记录平台>_指标`，若按请求平台构建会导致未指定平台 / 多平台时全部 miss |
| D6  | 新增同路径 `POST` JSON body 变体，`userId` 仍走查询参数                                                             | 数组走 JSON body 更稳；`userId` 保持查询参数与 `ProjectNoticeScanController` 约定一致，网关侧鉴权插件无需改动                              |
| D7  | `scanLatest/pendingNum` 为机机接口、不做鉴权（`a4cbf4a9` 回退初版鉴权）                                             | 与 `/scanIssue/queryAll` 等内部 API 约定一致；入参只暴露 repoId / branch 与聚合计数，不含敏感明细                                          |
| D8  | `List<@RequestBody RepoBranchReq>` 的元素级校验在服务层显式完成                                                     | `@RequestBody List` 的元素级 Bean Validation 不生效，非法元素若被静默丢弃会让调用方误以为入参全部有效，因此整体返回参数错误                |
| D9  | 最新扫描用 `ROW_NUMBER() OVER (PARTITION BY repo_id, branch ORDER BY modified DESC, id DESC)`                       | 与 `getScanByCommunity` 的 `MAX(modified)` 口径一致；`id` 兜底并列；`(repo_id, branch) IN (...)` 可命中 `idx_scan_repo_branch_modified`    |
| D10 | SQL 按 200 对分批，单次请求上限 500 对                                                                              | 控制单条 SQL 的行值 IN 长度与 Mongo `$in` 规模，防止巨型语句                                                                               |
| D11 | 待处理数用一次 Mongo 聚合（match + group by scanId）替代逐 scanId count                                             | 口径与 `getPendingRisksNum` 一致（`blockStatus != block` 且 `reviewStatus != 40`），N 次 count 变 1 次聚合                                 |
| D12 | `manualAnalysis/batch` 复用 `commonService.verifyCommunityPermission(userId, projectId)`                            | 与 `/export/community`、`/export/unconfirmed` 的横向鉴权门禁保持同一实现：全局 admin / platform_operater 放行，或该项目的 project_manager  |
| D13 | `PermissionException` 单独 catch 并以其 code / message 返回                                                         | 区分「权限不足」与「系统异常」，避免把鉴权失败包装成 500                                                                                   |

## 3. 涉及文件

| 文件                                                                      | 操作 | 说明                                                                                                                                                                                                                                                     |
| ------------------------------------------------------------------------- | ---- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `common/domain/ScanCommunityReq.java`                                     | 修改 | `platform` / `repository` / `branch` → `platformList` / `repositoryList` / `branchList`，getter / setter 防御性拷贝，null 归一为空列表                                                                                                                   |
| `common/domain/ScanCommunityDto.java`                                     | 修改 | 新增 `platformList` / `repositoryList`（防御性拷贝），保留 `platform` / `repository`                                                                                                                                                                     |
| `common/domain/RepoBranchReq.java`                                        | 新增 | `{repoId, branch}` 查询条件                                                                                                                                                                                                                              |
| `common/domain/LatestScanPendingVO.java`                                  | 新增 | `{repoId, branch, scanId, pendingNum}` 返回对象                                                                                                                                                                                                          |
| `analysis/controller/OpenScanController.java`                             | 修改 | GET 兼容参数 + `applyLegacySingleFilters` / `resolveFilterOrLegacy`；新增 `getScanByCommunityByPost`、`getLatestScanPendingNum`；`exportCommunityCount` 参数改为多选                                                                                     |
| `analysis/controller/OpenPersonScanController.java`                       | 修改 | 新增 `getPersonScanByCommunityByPost`                                                                                                                                                                                                                    |
| `analysis/controller/LicenseController.java`                              | 修改 | `batchManualAnalysis` 新增 `userId`（`@NotBlank`）/ `projectId`，接入 `verifyCommunityPermission`（#425 再接入 `verifyAnalysisItemsInProject`）                                                                                                          |
| `analysis/service/OpenScanService.java`                                   | 修改 | 新增 `getLatestScanPendingNum`；`exportCommunityCount` 签名改为列表                                                                                                                                                                                      |
| `analysis/service/LicenseService.java`                                    | 修改 | 新增 `verifyAnalysisItemsInProject`（#425）                                                                                                                                                                                                              |
| `analysis/service/impl/OpenScanServiceImpl.java`                          | 修改 | `normalizeFilterValues` / `toLowercaseSet` / `toFilterList`；缓存命中条件；`getScanByCommunity` 及 `fillMetricsFromRedis` 改为列表签名；`buildCommunityTotalRisksKeys`；新增 `getLatestScanPendingNum` / `validateRepoBranchPair` / `getPendingNumBatch` |
| `analysis/service/impl/OpenPersonScanServiceImpl.java`                    | 修改 | `resolveFilterValues` / `toLowercaseSet`；PR 统计与列表多选过滤                                                                                                                                                                                          |
| `analysis/service/impl/LicenseServiceImpl.java`                           | 修改 | 新增 `verifyAnalysisItemsInProject`（#425）                                                                                                                                                                                                              |
| `analysis/dao/TblScanMapper.java` + `mapper/analysis/TblScanMapper.xml`   | 修改 | 新增 `findLatestScanByRepoAndBranch`；`selectScanByIds`（#425）                                                                                                                                                                                          |
| `analysis/dao/RepoInfoMapper.java` + `mapper/analysis/RepoInfoMapper.xml` | 修改 | 新增 `selectProjectIdByRepoIds`（#425）                                                                                                                                                                                                                  |
| 测试（6 个文件）                                                          | 修改 | 新增 38 个 `@Test`：Controller 参数绑定 / 回退、Service 多选过滤与缓存、Redis 多平台求和、pendingNum 校验与分批、归属校验分支                                                                                                                            |

## 4. 关键规则细节

### 4.1 筛选值归一化（三处实现口径一致）

```text
normalize(list):  null → []; 否则 filter(非空白).map(trim)
resolve(list, legacy):
    normalized 非空 → normalized
    否则 legacy 非空白 → [legacy]
    否则 → []          # 等价于不过滤
```

- `OpenScanController.resolveFilterOrLegacy`：GET `/open/scan/repos` 与 `/export/community/count`。
- `OpenPersonScanServiceImpl.resolveFilterValues`：`/open/person/repos`（旧单值来自 `ScanCommunityDto` 自身字段）。
- `OpenScanServiceImpl.normalizeFilterValues`：服务层入口再归一化一次，不依赖调用方是否已回退。

### 4.2 缓存命中与回源

| 请求形态                         | 取数路径                                                                                                    |
| -------------------------------- | ----------------------------------------------------------------------------------------------------------- |
| 平台未传 / 单值，仓库 / 分支为空 | `getCachedOrFetchAndCache`：旁路开关为 Y 直接回源；否则读 `community_type_platform` 缓存，miss 时回源并写回 |
| 多平台，或仓库 / 分支任一非空    | `getScanByCommunityJsonObject` 直接回源，不读不写缓存                                                       |

### 4.3 Redis 指标 key 布局（开关 N）

- 社区告警总数 key：
  - 未指定平台 → `[community_totalRisksNum]`
  - 单平台 → `[community_<platform>_totalRisksNum]`
  - 多平台 → 记录中实际出现的不重复平台各一个 `community_<platform>_totalRisksNum`，`totalCount` 为这些 key 的值之和
- per-scan key：每条记录 8 个指标，key 固定为 `scanId_<记录自身平台>_<suffix>`，与 `PendingCountSchedule` 写入形态一致，不受请求平台大小写 / 数量影响。
- `multiGet` 返回值布局：前 `communityKeyCount` 个为社区总数，其后每条记录 8 个；`populateScanMetrics` 以 `communityKeyCount` 为起始下标。

### 4.4 `scanLatest/pendingNum`

- 入参：`List<RepoBranchReq>`；空列表 → 返回 `[]`；`size > 500` → `ScaException(PARAM_ERROR)`；任一元素 `repoId == null` 或 `branch` 空白 → `PARAM_ERROR`（整体拒绝）。
- SQL（每 200 对一批）：

```sql
SELECT t.id AS scanId, t.repo_id AS repoId, t.branch AS branch
FROM (
  SELECT s.id, s.repo_id, s.branch,
         ROW_NUMBER() OVER (PARTITION BY s.repo_id, s.branch ORDER BY s.modified DESC, s.id DESC) AS rn
  FROM tbl_scan s
  WHERE (s.repo_id, s.branch) IN ((?, ?), ...)
) t
WHERE t.rn = 1
```

- Mongo 聚合：`match { scanId ∈ scanIds, blockStatus ∉ [block], reviewStatus ≠ 40 }` → `group(_id: scanId).count()` → 映射为 `scanId → pendingNum`；无命中的 scanId 在结果中按 0 填充。
- 返回：`List<LatestScanPendingVO>`；没有扫描记录的 `repoId+branch` 组合不出现在结果中。

### 4.5 `manualAnalysis/batch` 鉴权链

1. `userId` 必填（`@NotBlank`）→ 缺失时参数错误。
2. `commonService.verifyCommunityPermission(userId, projectId)`：全局 admin / platform_operater 放行；否则必须是 `projectId` 对应项目的 project_manager；`projectId` 为空时仅全局角色可达。
3. （#425）`licenseService.verifyAnalysisItemsInProject(projectId, items)`：按 objectId 反查归属项目并 fail-closed，详见 `manual-analysis-scope-guard`。
4. 通过后进入既有 `batchManualAnalysis`。

## 5. 安全设计

| 威胁                                                 | 缓解                                                                                            |
| ---------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| 任意用户调用 `manualAnalysis/batch` 回写人工分析结论 | D12 角色门禁：无 `userId` 直接参数错误；非全局角色且非该项目 manager 返回 `PermissionException` |
| project_manager 夹带其他项目 objectId                | #425 归属一致性校验（fail-closed），见 `manual-analysis-scope-guard`                            |
| `scanLatest/pendingNum` 被滥用拉取大规模数据         | 单次 500 对上限 + 200 对分批；返回仅含聚合计数，不含问题明细；与既有内部 API 鉴权口径一致       |
| 多选列表注入 / 超长参数                              | 筛选值为精确匹配（集合 `contains`），不拼接 SQL；列表元素仅做 trim / 过滤                       |
| 导出接口参数重命名导致旧调用静默导出全量             | 旧单值参数显式回退（D2），三种空输入语义一致                                                    |

## 6. 风险 & 缓解

| 风险                                                                | 缓解                                                                                                                 |
| ------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `/manualAnalysis/batch` 新增必填 `userId`，存量调用方不传会参数错误 | 属预期收紧；接口文档与前端同步，灰度期先确认调用方均已传 `userId`                                                    |
| 多值请求绕过结果集缓存直查源，高频调用带来 DB 压力                  | 前端按需切换 POST JSON；必要时沿用 `sca.version.scan.cache.switch` 旁路开关策略观察                                  |
| 多平台 `totalCount` 依赖逐平台 key 求和，若某平台 key 缺失会少计    | key 由 `PendingCountSchedule` 按平台统一刷新；缺失按 0 处理，与单平台行为一致                                        |
| 行值 IN `(repo_id, branch)` 在部分 MySQL 版本的索引利用差异         | 已命中 `idx_scan_repo_branch_modified`（验证见 #416 评审）；必要时可改写为 `repo_id IN + branch IN` 再在应用层取最新 |
| 元素级校验缺失导致非法入参静默丢弃                                  | 服务层显式校验并整体返回参数错误（D8）                                                                               |

## 7. 跨仓影响

无跨仓代码改动。接口契约变化见 proposal「影响范围」；前端需按灰度节奏切换 POST JSON body，并在 `/manualAnalysis/batch` 补传 `userId`。

## 8. 验证方式

- 单测：`python scripts/run-mvn.py -Dtest=OpenScanControllerTest,OpenScanServiceImplTest,OpenPersonScanControllerTest,OpenPersonScanServiceImplTest,LicenseControllerTest,LicenseServiceImplTest test`
- CI：#416 通过 pre-commit + Build + license 扫描后合入；#425 的 `LicenseControllerTest,LicenseServiceImplTest` 51 例通过、pre-commit 通过。
