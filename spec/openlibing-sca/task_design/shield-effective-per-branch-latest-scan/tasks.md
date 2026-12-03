# shield-effective-per-branch-latest-scan — 实现任务

## 进度: 5/5 complete

- [x] Task 1: 新增 collectLatestScanPerBranch（以 platform#branch 为去重键、基于 created DESC 排序取首次出现）；dealWithShieldRole 版本扫描改取各分支最新一次，PR 扫描 platform 过滤后补判空修复 get(0) 潜在越界
- [x] Task 2: getshieldRoleHitsNumber 签名扩展为 List<String> scanIds（mongo 查询 is → $in），effectiveRole 命中数统计与屏蔽生效范围对齐
- [x] Task 3: saveTblScan 循环回写各分支最新扫描 file_num（getOrDefault 保底 0）；TblScanDMMapper 新增 uploadFileNumBatch 批量回写（Java 接口 + XML CASE WHEN + IN 单条 SQL，避免 N+1 写）
- [x] Task 4: 屏蔽匹配忽略大小写——新增 matchesShieldPatternIgnoreCase / lowerCase，getshieldRleHitNum 与 dealWithRole 接入，dealWithRole vendor 作 map key 前统一转小写，命中后保留原始规则文本
- [x] Task 5: 单测——既有用例适配新签名并验证 uploadFileNumBatch；新增多分支分组生效、多平台同名分支均生效、忽略大小写匹配语义 / vendor+component 命中 / 命中数三类用例及 extractScanIdInValues 辅助方法

## 交付记录

- PR：openlibing/openlibing-sca#398（ms_effective → master，已合并，标签 ai-assisted / lgtm / approved）
- 关联 Issue：openlibing/openlibing-sca#158（Fixes）
- 变更规模：+298 -29，4 文件，3 commits
