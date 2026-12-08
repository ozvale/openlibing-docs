# winmac-binary-sec-option-scan 实现任务（后端 openlibing-cicd）

> 按 P2 编码顺序排列。每项完成后打勾。增量行覆盖率 ≥80%（后端仓普通仓阈值，用 `.agents/scripts/incremental_coverage.py` 实测）。
> 跨仓协同：插件仓 `security-compilation-options-action` 改动属独立 PR 链路（走 `gitcode-action-development`），本 tasks.md 仅列后端仓改动。

## 1. DTO + Entity 加 platform 字段

- [ ] `SecOptionScanFileDetailDTO` 新增 `platform` 字段（String，elf/pe/macho）
- [ ] `SecOptionScanFileDetailEntity` 新增 `platform` 字段（对应 DB 列）
- [ ] `SecOptionScanFileDetailMapper`(+.xml) INSERT/SELECT 含 `platform` 列
- [ ] `SecOptionScanReportDTO` 确认 `overviewData: Map<String,Object>` 通用接收 `optionOrder`/`name`/`description`/`scanned`/`averageRate`（无需结构改动，仅验证反序列化）

## 2. DB migration（ALTER TABLE 加 platform 列）

- [ ] Liquibase changeSet（按仓内既有迁移规范命名，如 `2026xxxx-add-sec-option-scan-file-detail-platform`）：`ALTER TABLE sec_option_scan_file_detail ADD COLUMN platform varchar(16) DEFAULT NULL COMMENT '文件平台 elf/pe/macho（插件魔数判定）' AFTER file_name`
- [ ] 本地数据库执行 changeSet 验证列已加（`SHOW CREATE TABLE sec_option_scan_file_detail`）
- [ ] BETA 环境 schema 核实：`sec_option_scan_file_detail` 已有 `platform` 列（详见设计分析文档 §2.5.1 实测表结构）

## 3. SecOptionScanServiceImpl 改造（数据驱动迭代 + enrich 删除 + 白名单 per-record）

### 3.1 渲染/导出/extract 迭代源改造

- [ ] `buildOverviewOptions`（`:1064`）：迭代源从 `ALL_OPTION_KEYS` 改为 `overviewData.optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 `optionOrder` 时）
- [ ] `buildFileSecOptionItem`（`:1182`）：同上迭代改造；`rawOptions[key]` 缺失补 `UNSCANNED`（既有语义保留）；`platform` 透传到 VO
- [ ] 导出 Excel Sheet1（`:2336`）/Sheet2（`:2380`）：列动态（迭代 `optionOrder`/Map 值），列名取 `options[key].name`（缺回退 `OPTION_DISPLAY_NAMES`）
- [ ] `extractScanOptionsFromOverviewData`（`:1341`）：从「`ALL_OPTION_KEYS ∩ options`」改为「`optionOrder` 或 `options.keySet()` 过滤 Map 值」，保留 `averageRate` 过滤（标量自动滤掉，详见设计分析文档 §2.5.5）

### 3.2 展示元数据源迁移 + enrich 注入删除

- [ ] `name`/`description` 取值：从 `overviewData.options[key].name`/`description` 取；缺则回退 `SecOptionConstants.OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`（legacy 兜底）
- [ ] `scanned` 取值：从 `overviewData.options[key].scanned` 取；缺则视为 `false`（legacy 记录兼容）
- [ ] `enrichOverviewData`（`:1968, :2026`）：对固定 14 注入 `scanned:false` 的逻辑**删除**（`scanned` 由插件显式声明，§7.5 A 方案）

### 3.3 备案白名单改 per-record

- [ ] `validateOptionKeys`（`:1802-1812`）：从「全局 `ALL_OPTION_KEYS.contains(key)`」改为「查 record 的 `overview_data.optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 `optionOrder` 时）校验」
- [ ] SQL 安全不降级：`optionKey` 仍经 server-side 校验后才进查询（参数化）；`optionOrder`/`keySet` 来自存储 blob（server-side 权威，非客户端直传）
- [ ] 验证三处白名单调用点（`:1422` saveFiling / `:1625` listFiling / `:1832` listFilers）均走 per-record 校验

### 3.4 filing 衍生字段不变（验证保留）

- [ ] `confirmedFiles`/`confirmationCoverage`（`:1082-1089`）：渲染时从 `sec_option_filing` 表 + `applicableFiles` 计算，append 到 VO（非 pass-through，filing 数据只在后端侧）——确认未误改

## 4. legacy 兜底分支

- [ ] legacy record（无 `optionOrder`）迭代回退 `ALL_OPTION_KEYS`（`SecOptionConstants` 保留作兜底，不删）
- [ ] legacy record `options[key].name` 缺失回退 `OPTION_DISPLAY_NAMES`
- [ ] legacy record `options[key].description` 缺失回退 `OPTION_DESCRIPTIONS`
- [ ] legacy record `options[key].scanned` 缺失视为 `false`（与历史展示一致）
- [ ] legacy record 备案白名单按 record `keySet(Map 值)` 校验（legacy 即 14 项）

## 5. 单测（覆盖新 record 全 key + legacy 回退 + 混合 + filing per-record + 导出动态列）

- [ ] 新 record 全 key 迭代（22 key：ELF 14 + PE 8 + Mach-O 8，详见设计分析文档 §2.3.1 主目录）：`optionOrder` 保序、`name`/`description`/`scanned` 从 `options[key]` 取
- [ ] legacy record 回退（无 `optionOrder`、`options[key]` 无 `name`/`description`/`scanned`）：迭代回退 `ALL_OPTION_KEYS`，展示名回退 `OPTION_DISPLAY_NAMES`
- [ ] 混合 record（ELF + PE + Mach-O）：迭代 `optionOrder` union 22 key，`fileDetails[].platform` 透传，absent key 补 `UNSCANNED`
- [ ] `averageRate` 过滤：新/legacy record 均滤掉 `options.averageRate` 标量（不进迭代）
- [ ] filing per-record 白名单：新 record（key 集 = `optionOrder`）拒绝非 record key；legacy record（key 集 = 14）拒绝非 14 key；SQL 参数化验证
- [ ] 导出动态列：列数 = `optionOrder.size()`，列名取 `options[key].name`（缺回退常量）
- [ ] `enrichOverviewData` 不再注入 `scanned:false`（验证删除）
- [ ] `confirmedFiles`/`confirmationCoverage` 渲染时算（验证非 pass-through）

## 6. 存量数据回归（318 records / 43458 file_details，详见设计分析文档 §2.5）

- [ ] 存量 record 抽样渲染：概览/文件详情展示与今天一致（legacy 兜底分支生效）
- [ ] 存量 record 备案白名单：按 record `keySet(Map 值)` 校验（legacy 即 14 项）
- [ ] 存量 record 导出：列数 14（回退 `ALL_OPTION_KEYS`），列名回退 `OPTION_DISPLAY_NAMES`
- [ ] 存量 file_detail `platform` 列为 NULL（历史数据无 platform，前端展示兼容）

## 7. 联调（插件新格式上报 → 后端存储 → 概览/文件详情/导出/备案全链路）

- [ ] 插件新格式上报（`optionOrder` + `name`/`description`/`scanned` + `fileDetails[].platform` + 新 key）→ 后端 `SecOptionScanReportDTO` 接收
- [ ] 后端存储 `overview_data` blob（json 吸收新字段）+ `sec_option_scan_file_detail.platform` 列
- [ ] 概览查询：迭代 `optionOrder`，新 key 友好名可见（VO 已带 `name`）
- [ ] 文件详情查询：`fileDetails[].platform` 透传，absent key 补 `UNSCANNED`
- [ ] 导出 Excel：动态列（22 列），列名取 `options[key].name`
- [ ] 备案白名单：per-record 校验（新 key 进 record `optionOrder` 即可备案）
- [ ] 备案衍生字段：`confirmedFiles`/`confirmationCoverage` 渲染时算

## 8. Phase 3.5 五步闸门（提 PR 前必过）

- [ ] ① 增量行覆盖率 ≥80%（有行为变化，强制）——`.agents/scripts/incremental_coverage.py` 实测
- [ ] ② pre-commit 全部 Passed（始终）——`pre-commit run --files <变更文件...>`
- [ ] ③ 本地预检视收敛（始终）——多子代理多轮，末轮零新增意见
- [ ] ④ 全部 SPEC 文档设计点覆盖度比对通过（Standard/Full）——design.md §1-7 章节逐条核对
- [ ] ⑤ 本地多服务联调（改动涉及服务/接口/数据，适用）——按《需求开发自验证》文档执行

## 9. Phase 4 业务 PR

- [ ] PR 标题：`feat(sec-option): pass-through windows/macos binary scan support`（conventional commit）
- [ ] PR 描述：变更摘要 + 验证现状 + 关联 Issue（`Refs openlibing/security-compilation-options-action#76`，跨仓完整 URL）
- [ ] `ai-assisted` 标签（追加，保留已有标签）
- [ ] 关联 Issue：Refs https://gitcode.com/openlibing/security-compilation-options-action/issues/76

## 10. Phase 5 收尾归档

- [ ] 交付归档 docs PR（Standard/Full 必做）：`spec-<repo-name>-<change-name>-archive` 分支，提交 `archive.md` + spec 增量
- [ ] spec 漂移检测：实现与 design.md 一致（无偏离）或同步更新 spec
- [ ] 候选池记录（业务 PR 完成或合入后）：`python .agents/scripts/self_evolve.py record ...`（如有改进点）
