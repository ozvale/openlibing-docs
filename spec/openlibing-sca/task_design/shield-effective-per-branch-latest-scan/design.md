# shield-effective-per-branch-latest-scan — 技术设计

## 方案概述

单仓单 PR 内完成两组修复：

1. **按分支匹配各分支最新扫描**：新增 `collectLatestScanPerBranch(tblScans)`——`selectByComAndRepo` 结果已按 created DESC 排序，单次遍历以 `platform + "#" + branch` 为去重键，首次出现即为该平台该分支最新一次扫描。`dealWithShieldRole` 中版本扫描的生效 scanIds 与 `file_num` 回写对象均改为该分组结果；PR 扫描保持整体最新一次。命中数统计 `getshieldRoleHitsNumber` 签名扩展为 `List<String> scanIds`，mongo 查询由 `is` 改为 `$in`，与生效范围对齐。
2. **批量回写**：`TblScanDMMapper` 新增 `uploadFileNumBatch`，XML 用 `CASE WHEN id THEN file_num END` + `WHERE id IN` 的单条 update，一次 DB 交互回写全部分支最新扫描的 `file_num`。
3. **忽略大小写匹配**：新增 `matchesShieldPatternIgnoreCase(pattern, text)`（统一转 `Locale.ROOT` 小写后复用既有 `matchesShieldPattern` 通配符实现）与 null 安全的 `lowerCase`；`getshieldRleHitNum`、`dealWithRole` 接入，`dealWithRole` 中 vendor 作 map key 前统一转小写。

## 关键决策

1. **内存分组而非新增 DB 查询**：`selectByComAndRepo` 已按 created DESC 排序，单次遍历取 `platform#branch` 键首次出现即为各分支最新，无需改动 SQL 或新增按 branch 维度的查询。
2. **去重键拼入 platform**：未传 platform 时同分支名可能在 gitee / gitcode 等多平台各有一条最新扫描，仅按 branch 去重会互相挤占；键为 `platform + "#" + branch` 保证多平台同名分支均生效（有专门单测覆盖）。
3. **命中数统计与生效范围保持一致**：`effectiveRole` 内的命中数预览若仍只查整体最新一次扫描，统计口径与实际屏蔽范围不一致；随生效 scanIds 一并扩展为 `$in` 查询。
4. **PR 扫描保持整体最新一次并补判空**：PR 扫描是"对仓库当前代码的人工扫描"，无多分支语义；platform 过滤后列表可能为空，补一次判空修复原 `get(0)` 潜在越界。
5. **file_num 用单条批量 SQL 回写**：新增 `uploadFileNumBatch`（CASE WHEN + IN）替代循环逐条 update，避免分支多时的 N+1 写放大；`saveTblScan` 用 `getOrDefault(id, 0)` 保持"无命中写 0"的原语义。
6. **匹配统一忽略大小写且保留原规则文本**：与扫描侧 `applyVendorShieldRule` 的大小写无关行为对齐，避免"立即生效"与"命中数预览"结果和实际屏蔽不一致；vendor 作 map key 前统一 lowerCase 使 "Org.SpringFramework" 与 "org.springframework" 可命中；命中后 `shieldRole` 字段仍记录原始规则文本，便于前端展示。
7. **null 安全口径**：pattern 为 null 返回 false（不屏蔽），text 为 null 视为空串，`lowerCase` 为 null 安全转小写，均有单测固化语义。

## 涉及文件

| 文件                                             | 操作 | 说明                                                                                                                                                                                                                                                                                                                                                                           |
| ------------------------------------------------ | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| analysis/service/impl/ShieldRoleServiceImpl.java | 修改 | 新增 collectLatestScanPerBranch / matchesShieldPatternIgnoreCase / lowerCase；dealWithShieldRole 版本扫描取各分支最新、PR 扫描补判空、回写对象改为最新集合；effectiveRole 命中数按各分支最新扫描集合统计；saveTblScan 循环赋值 + 批量回写；getshieldRleHitNum 与 dealWithRole 接入忽略大小写匹配、vendor key 转小写                                                            |
| dm/dao/TblScanDMMapper.java                      | 修改 | 新增 uploadFileNumBatch(List&lt;TblScan&gt;) 批量回写 mapper 方法                                                                                                                                                                                                                                                                                                              |
| mapper/dm/TblScanDMMapper.xml                    | 修改 | 新增 uploadFileNumBatch update：CASE WHEN id THEN file_num END + WHERE id IN（foreach 生成），单条 SQL 批量回写 file_num                                                                                                                                                                                                                                                       |
| src/test/.../ShieldRoleServiceImplTest.java      | 修改 | 既有用例适配 scanIds 新签名与 uploadFileNumBatch 验证（ArgumentCaptor）；新增 testDealWithShieldRole_LatestScanPerBranch、testDealWithShieldRole_MultiPlatformSameBranch_AllEffective、testMatchesShieldPatternIgnoreCase_BasicSemantics、testDealWithRole_VendorAndComponentIgnoreCase、testGetshieldRleHitNum_VendorAndComponentIgnoreCase 及 extractScanIdInValues 辅助方法 |

## 风险 & 缓解

- 生效范围扩大属行为增强：屏蔽规则现在同时作用于各分支最新扫描的全部 issue（mongo updateMulti 范围扩大），命中数统计口径同步变化，存量仓库前端展示的命中数可能上升——与 Issue #158 "按分支生效"的预期语义一致，发布说明已标注。
- 批量 CASE WHEN SQL 长度：分支很多的仓库单条 SQL 变长；生效链路以单仓库为范围，分支数量级有限，风险可控。
- 忽略大小写放宽匹配：原本因大小写不一致而漏屏蔽的组件现在会被正确屏蔽，属修复预期；通配符实现与 `validateShieldRolePattern` 的 ReDoS 校验入口均未改动。

## 跨仓影响

无代码跨仓影响；屏蔽匹配与仓内扫描侧 `OpenScanDMServiceImpl#applyVendorShieldRule` 语义对齐；本 spec 归档到 openlibing-docs 仓（docs PR 提交）。
