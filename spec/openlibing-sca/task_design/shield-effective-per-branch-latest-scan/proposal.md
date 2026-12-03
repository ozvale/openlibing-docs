# shield-effective-per-branch-latest-scan

## 需求

修复屏蔽规则生效链路（`/shield/role/effective`）只对整体最新一次版本扫描生效的问题：同一仓库存在多分支时，将版本扫描结果按平台 + 分支分组、取每个分支最新一次扫描参与屏蔽生效，使命中数统计与 `file_num` 回写同步覆盖各分支最新扫描；同时将屏蔽匹配统一为忽略大小写，与扫描时的屏蔽行为对齐。

业务 Issue：openlibing/openlibing-sca#158（Fixes）。

交付 PR：openlibing/openlibing-sca#398（已合并，ms_effective → master）。

## 背景

- `dealWithShieldRole` 原逻辑对版本扫描结果只取 `get(0)`（整体最新一次扫描）的 scanId 到 mongo 生效查询并回写 `file_num`；`selectByComAndRepo` 返回的是按 created DESC 排序的全部分支扫描记录，同一仓库多分支时，其余分支的最新扫描不参与屏蔽生效，屏蔽结果与各分支实际状态不一致。
- 扫描侧 `OpenScanDMServiceImpl#applyVendorShieldRule` 匹配与大小写无关，但生效链路的 `matchesShieldPattern` 区分大小写，vendor / component 大小写不一致时，"立即生效"与"命中数预览"的结果会与实际屏蔽情况不符。

## 验收标准

- [x] 版本扫描按 platform + branch 分组，取每组最新一次扫描参与屏蔽生效（`collectLatestScanPerBranch` 基于查询结果 created DESC 排序取首次出现）
- [x] 未传 platform 时去重键为 `platform#branch`，多平台同名分支互不挤占、均参与生效
- [x] 命中数统计 `getshieldRoleHitsNumber` 从单 scanId 扩展为 scanIds 集合（mongo 查询由 `is` 改为 `$in`），与屏蔽生效范围一致
- [x] PR（人工）扫描仍取整体最新一次；platform 过滤后重新判空，修复原 `get(0)` 潜在越界
- [x] `saveTblScan` 循环回写每个分支最新扫描的 `file_num`，通过新增 `uploadFileNumBatch` 单条批量 SQL 完成，避免 N+1 写
- [x] 屏蔽匹配忽略大小写：新增 `matchesShieldPatternIgnoreCase` 与扫描时 `applyVendorShieldRule` 行为一致；`dealWithRole` 的 vendor 作为 map key 统一转小写，命中后保留原始规则文本
- [x] `getshieldRleHitNum` 命中数预览接入忽略大小写匹配
- [x] `ShieldRoleServiceImplTest` 覆盖多分支分组生效、多平台同名分支、忽略大小写（匹配语义 / vendor+component 命中 / 命中数）场景，既有用例适配新签名

## 影响范围

- openlibing-sca 仓：analysis 模块 ShieldRoleServiceImpl、dm 模块 TblScanDMMapper（Java 接口 + XML）、ShieldRoleServiceImplTest
- 接口契约变化：`/shield/role/effective` 入参出参不变，无外部契约变化；`TblScanDMMapper` 新增内部 mapper 方法 `uploadFileNumBatch`；`getshieldRoleHitsNumber` 为仓内 public 方法签名调整（`scanId` → `List<String> scanIds`）
