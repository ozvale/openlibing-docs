# Tasks: 安全编译选项插件支持windows和macos的二进制扫描（后端 v4）

> FE 需求名称：安全编译选项插件支持windows和macos的二进制扫描
> 业务 Issue（跨仓）：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> 仓库：openlibing-cicd（后端开发，Full 模式）
> change-name：winmac-binary-sec-option-scan
> spec 版本：v4（驳回复用 key，各平台独立 key）
> 权威设计源：`sec-option-windows-macos-analysis.md` §2.6（v4 目录）、§2.2（协议）、§2.5（DB）、§2.5.5（averageRate 兼容）

---

## P2 编码任务清单

### 1. DTO + Entity 加 platform 字段

- [ ] 1.1 `SecOptionScanReportDTO`：fileDetail 子结构（`SecOptionFileDetailDTO` 内嵌或同级）加 `private String platform;` 字段（elf/pe/macho，per-file 单一）；Javadoc 注释说明「文件平台 elf/pe/macho（插件魔数判定）」。
- [ ] 1.2 `SecOptionScanFileDetailEntity`：加 `@TableField("platform") private String platform;` 字段，对应 DB 新增 `platform varchar(16)` 列；Javadoc 注释。
- [ ] 1.3 `SecOptionOverviewVO.OverviewOption`：加 `private String name;` 与 `private String description;` 字段（pass-through 自 `overviewData.options[key]`）；Javadoc 注释。
- [ ] 1.4 `SecOptionFileDetailVO.FileSecOptionItem`：加 `private String platform;` 字段（pass-through 自 `fileDetail.platform`）；Javadoc 注释。
- [ ] 1.5 单测：DTO/Entity/VO 字段 Jackson 序列化/反序列化测试（`platform`/`name`/`description` 字段往返）。

### 2. DB migration（ADD COLUMN platform）

- [ ] 2.1 编写 DDL：`ALTER TABLE sec_option_scan_file_detail ADD COLUMN platform varchar(16) DEFAULT NULL COMMENT '文件平台 elf/pe/macho（插件魔数判定）' AFTER file_name;`
- [ ] 2.2 在 `repos/openlibing-cicd` 工程的 migration 脚本目录（若有 Flyway/Liquibase）或 `scripts/` 下新增迁移脚本；若仓无迁移框架，记录 DDL 待 BETA 手工执行（属后端 Full 模式 schema 迁移，随 pass-through 重构同批交付）。
- [ ] 2.3 BETA 环境执行 DDL（通过本机只读账号先 `SHOW CREATE TABLE sec_option_scan_file_detail` 确认当前无 `platform` 列；DDL 属写操作，需 DBA 授权或走运维流程，AI 不直接执行）。
- [ ] 2.4 验证：`SHOW CREATE TABLE sec_option_scan_file_detail` 确认 `platform` 列存在；`SecOptionScanFileDetailEntity` `@TableField("platform")` 映射正常（MyBatis-Plus 自动映射）。
- [ ] 2.5 存量数据兼容：`platform` 列 DEFAULT NULL，存量 43458 file_details 的 `platform` 为 NULL——后端渲染时 `platform` 缺失视为 `null`/不展示（legacy record 无 platform 字段，与今天一致）。

### 3. SecOptionScanServiceImpl 改造（4 子节）

#### 3.1 `buildOverviewOptions`（:1061-1103）数据驱动

- [ ] 3.1.1 新增私有辅助方法 `resolveOptionKeys(Map<String, Object> overview)`：从 overviewData 解析出有序 key 集——`optionOrder` 优先（新 record），无则 `options.keySet()` 过滤 Map 值（legacy record，过滤 `averageRate` 等标量），再无则 `ALL_OPTION_KEYS` 兜底（极端 corrupt）；legacy record 按 `ALL_OPTION_KEYS` 顺序排序。
- [ ] 3.1.2 新增私有辅助方法 `resolveOptionDetails(Map<String, Object> overview)`：从 overviewData 解析出 `Map<String, Map<String, Object>>`（key→optionDetail），过滤 `averageRate` 等标量。
- [ ] 3.1.3 改造 `buildOverviewOptions:1064`：`for (String key : SecOptionConstants.ALL_OPTION_KEYS)` → `for (String key : resolveOptionKeys(enrichedDet))`；每 key 取 `name`/`description` pass-through（缺失回退 `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`）；`scanned`/`totalFiles`/`applicableFiles`/`yesCount`/`rate` pass-through；`confirmedFiles`/`confirmationCoverage` 仍按 `filingStats` 渲染时算（不变）。
- [ ] 3.1.4 单测：覆盖新 record（optionOrder 30 key）、legacy record（无 optionOrder，14 key 按 ALL_OPTION_KEYS 顺序）、混合（部分 key 有 name 部分无）、极端 corrupt（options 为空）。

#### 3.2 `buildFileSecOptionItem`（:1173-1182）per-record 数据驱动

- [ ] 3.2.1 改造 `buildFileSecOptionItem:1182`：`for (String key : SecOptionConstants.ALL_OPTION_KEYS)` → `for (String key : resolveOptionKeys(overview))`；缺失 key 补 `UNSCANNED`（与今天语义一致）；`platform` pass-through 自 `detail.platform` 进入 VO。
- [ ] 3.2.2 注意：`buildFileSecOptionItem` 的 `overview` 上下文需从 record 获取（调用方 `buildFileSecOptionItems:1156` 传入 record 的 overviewData）；改造调用链确保 overview 传递。
- [ ] 3.2.3 单测：覆盖 legacy record（14 key，`UNSCANNED` 补全）、新 record（30 key，每文件本平台子集）、混合 record（三平台文件混合，每 key 仅一平台产出）。

#### 3.3 Excel 导出（:2336, :2380）动态列

- [ ] 3.3.1 改造 Sheet1（option 概览）`:2336`：`List<SecOptionOptionExcelRow> rows = new ArrayList<>(SecOptionConstants.ALL_OPTION_KEYS.size());` → 按记录 `resolveOptionKeys(overview)` 大小初始化；`for (String key : SecOptionConstants.ALL_OPTION_KEYS)` → `for (String key : resolveOptionKeys(overview))`；列名取 `overviewData.options[key].name`，缺失回退 `OPTION_DISPLAY_NAMES`。
- [ ] 3.3.2 改造 Sheet2（file detail）`:2380`：同上动态列；列名取 `overviewData.options[key].name`，缺失回退 `OPTION_DISPLAY_NAMES`。
- [ ] 3.3.3 `SecOptionOptionExcelRow` / `SecOptionFileResultExcelRow` 若为固定列结构，改为动态列（List<String> 列名 + List<Map<String,String>> 行）；或保留固定列 + 用 Apache POI 动态写列（按 record optionOrder 写表头 + 行单元格）。
- [ ] 3.3.4 单测：覆盖 legacy record（14 列）、新 record（30 列）、混合 record（动态列数）。

#### 3.4 `extractScanOptionsFromOverviewData`（:1341-1367）optionOrder/keySet + Map 值过滤

- [ ] 3.4.1 改造 `extractScanOptionsFromOverviewData:1354`：`for (String key : SecOptionConstants.ALL_OPTION_KEYS) { if (optionsMap.containsKey(key)) ... }` → 迭代 `optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 optionOrder 时，`value instanceof Map` 才加入 `scanned`）；自动滤掉 `averageRate` 等标量。
- [ ] 3.4.2 返回逗号分隔的实际扫描 key 列表（保持原返回类型 `String`）；空时返回 null（与今天一致）。
- [ ] 3.4.3 单测：覆盖 legacy record（14 key）、新 record（optionOrder 30 key，averageRate 滤掉）、`averageRate` 混在 options 内的场景。

### 4. legacy 兜底（SecOptionConstants 保留 + enrichOverviewData 删除注入 + computeFilingCoverage 适配）

- [ ] 4.1 `SecOptionConstants.java`：**保留全部常量不删**——`ALL_OPTION_KEYS`（14 ELF key）+ `OPTION_DISPLAY_NAMES` + `OPTION_DESCRIPTIONS` + `UNSCANNED_VALUE`/`N_A_VALUE`/`FILING_VALUE_YES`/`FILING_STATUS_*`/`SCAN_VALUE_*`；Javadoc 注释更新为「legacy 兜底常量，历史 record（无 optionOrder/name/description）回退此常量决定顺序与展示名」。
- [ ] 4.2 改造 `enrichOverviewData:1961-1989`：**删除**对固定 14 注入 `scanned:false` 的逻辑（`:1968` 的 `for (String key : SecOptionConstants.ALL_OPTION_KEYS)` + `:1981-1986` 的 `else { unscanned.put("scanned", false); flat.put(key, unscanned); }`）；保留 `options` 子对象提升到 flat + `rate` 字符串化（`-1` → `N/A`），按实际 key 集（`resolveOptionKeys`）处理。
- [ ] 4.3 改造 `computeFilingCoverage:2021-2026`：`for (String key : SecOptionConstants.ALL_OPTION_KEYS)` → `for (String key : resolveOptionKeys(flatOverview))`；累加 `applicableFiles`（过滤 Map 值，自动滤掉 `averageRate` 等标量）。
- [ ] 4.4 单测：覆盖 legacy record（无 optionOrder，回退 ALL_OPTION_KEYS 顺序）、新 record（optionOrder 30 key）、`scanned` 缺失（legacy）vs 插件显式声明（新 record）。

### 5. `validateOptionKeys`（:1802-1812）per-record 白名单改造

- [ ] 5.1 改造 `validateOptionKeys:1802` 签名：从 `validateOptionKeys(List<String> optionKeys)` → `validateOptionKeys(List<String> optionKeys, Long recordId)`（或 `Set<String> allowedKeys`，由调用方决定）；方法内按 record 的 `overview_data` 解析 `optionOrder`/`options.keySet()` 过滤 Map 值生成 `Set<String> allowedKeys`，校验每个 `optionKey ∈ allowedKeys`。
- [ ] 5.2 新增私有辅助方法 `resolveAllowedKeys(Long recordId)`：按 recordId 反查 `sec_option_scan_record` 取 `overview_data` → 解析 `optionOrder`/`options.keySet()` 过滤 Map 值生成 `Set<String>`；record 不存在时返回空集合（拒绝所有，安全失败）。
- [ ] 5.3 改造 `saveFiling:1422` 调用点：`validateOptionKeys(items.stream().map(...).toList())` → `validateOptionKeys(items.stream().map(...).toList(), recordId)`（`recordId` 已在 `saveFiling:1387` 解析）。
- [ ] 5.4 改造 `listFiling:1625` 调用点：query 携带 `recordId`/`projectId` → 反查 record（s）→ `optionOrder`/keyset union 作为白名单；若 query 跨多 record，取 union（任一 record 含该 key 即放行）。
- [ ] 5.5 改造 `listFilers:1832` 调用点：同 5.4。
- [ ] 5.6 SQL 安全自检：白名单仍是 server-side 集合判定（`allowedKeys.contains(key)`），`optionKey` 作为参数化查询入参前已通过白名单校验——确认 `SecOptionFilingMapper` 所有 SQL 均用 `#{...}` 参数化，无字符串拼接。
- [ ] 5.7 单测：覆盖 legacy record（14 key 白名单）、新 record（30 key 白名单）、跨 record query（union 白名单）、record 不存在（空集合，拒绝所有）、恶意 optionKey（`'; DROP TABLE--` 被拒）。

### 6. 单测（覆盖新 record 30 key + legacy 14 key 回退 + 混合 + filing per-record + 导出动态列）

- [ ] 6.1 `SecOptionScanServiceImplTest` 新增/扩展测试用例：
  - 新 record（optionOrder 30 key，options[key] 含 name/description/scanned）→ `buildOverviewOptions` 30 项、`name/description` pass-through 正确。
  - legacy record（无 optionOrder，options[key] 仅 yesCount/applicableFiles/rate）→ 14 项按 ALL_OPTION_KEYS 顺序、`name/description` 回退 OPTION_DISPLAY_NAMES/DESCRIPTIONS。
  - 混合 record（optionOrder 含部分 key，options 部分有 name 部分无）→ pass-through + 回退混合正确。
  - `averageRate` 混在 options 内 → 自动滤掉，不进迭代、不进白名单。
  - 三平台混合 fileDetails（elf + pe + macho）→ 每文件本平台 key 子集、缺失补 UNSCANNED、platform pass-through。
- [ ] 6.2 `validateOptionKeys` per-record 白名单测试：见 5.7。
- [ ] 6.3 Excel 导出动态列测试：见 3.3.4。
- [ ] 6.4 `extractScanOptionsFromOverviewData` 测试：见 3.4.3。
- [ ] 6.5 `enrichOverviewData` 删除注入测试：见 4.4。
- [ ] 6.6 增量覆盖率检查：本轮新增/修改代码行覆盖率 ≥80%（普通仓默认阈值）；用 `.agents/scripts/incremental_coverage.py` 实测，出示数值。

### 7. 存量回归（BETA 318 records / 43458 file_details）

- [ ] 7.1 BETA 环境部署新版本后端（灰度或全量，由运维决定）。
- [ ] 7.2 抽样验证存量 318 records：
  - 概览渲染：顺序按 legacy `ALL_OPTION_KEYS` 兜底，展示名回退 `OPTION_DISPLAY_NAMES`，与今天一致。
  - 文件详情：`UNSCANNED` 补全逻辑保留，`platform=null` 不展示。
  - Excel 导出：动态列对 legacy record 仍 14 列，列名回退 `OPTION_DISPLAY_NAMES`。
  - 备案白名单：按 record 的 14 key 校验，与今天一致。
  - averageRate：自动滤过不进迭代、不进白名单。
- [ ] 7.3 抽样验证 43458 file_details：`raw_options`/`options` JSON 渲染正常，无 NPE、无类型转换异常。
- [ ] 7.4 回归报告：记录抽样数量、通过率、异常清单（若有）。

### 8. 联调（与插件仓 winmac 脚本端到端）

- [ ] 8.1 与插件仓 `security-compilation-options-action` winmac 脚本（`sec_option_scan_winmac.py`，lief）联调：插件产出 v4 30 key payload → POST `/sec-option/report` → 后端 pass-through 存储 → 概览/文件详情/导出渲染正确。
- [ ] 8.2 三平台混合 record 联调：同一 record 含 elf + pe + macho 文件 → `overviewData.options` 是三平台 key 的 union（≤30 key）、每 key 仅聚合本平台文件、`fileDetails[].platform` per-file 单一。
- [ ] 8.3 备案联调：对新 record（30 key）执行 saveFiling/listFiling/listFilers，白名单按 record 的 30 key 校验，跨 record query union 正确。
- [ ] 8.4 联调环境：`openlibing-local-env` skill 拉起本地多服务联调环境；按《需求开发自验证》文档逐条执行留证。

### 9. Phase 3.5 五步本地闸门（提 PR 前逐项通过）

- [ ] 9.1 ①增量覆盖率实测 ≥80%（普通仓默认阈值）：用 `.agents/scripts/incremental_coverage.py` 实测，出示数值（`X% = 覆盖行 / 可测行`）。
- [ ] 9.2 ②pre-commit 全部 Passed：对本次变更文件执行 `pre-commit run --files <变更文件...>`，修复至全部 Passed；钩子自动修复的格式改动一并纳入本次 commit。
- [ ] 9.3 ③本地预检视收敛：按 `gitcode-pr-review` 本地预检视模式对 `<base>...HEAD` 全量 diff 检视（16 维度 + `coding-standards` Java 规则），多子代理并发多轮直到末轮零新增意见；产出意见清单并逐条修复，不发布远端评论。
- [ ] 9.4 ④全部 SPEC 文档设计点覆盖度比对通过：本 design.md（7 章）+ proposal.md（10 条验收）+ tasks.md（10 节）逐条比对实现，输出「设计点 | 来源文档 | 是否覆盖 | 实现证据 | 未覆盖原因/降级说明」。
- [ ] 9.5 ⑤本地多服务联调：改动涉及服务/接口/数据 → 按《需求开发自验证》文档逐条执行通过（含接口/数据/操作日志证据）。

### 10. Phase 4 PR + Phase 5 归档

- [ ] 10.1 Phase 4 业务 PR：用户明确指令后执行；用户输入业务 PR 目标主仓 Release 分支（如 `release_20260615_iter1`，日期每次迭代会变，AI 不可假设）+ PR 标题（必须包含 FE 需求名称「安全编译选项插件支持windows和macos的二进制扫描」）。
- [ ] 10.2 PR 描述：`Refs https://gitcode.com/openlibing/security-compilation-options-action/issues/76`（跨仓引用完整 URL，**不用 `Fixes`**——Issue 关闭时机是 beta 验收通过而非代码合入）+ 变更摘要（pass-through 重构 + platform 列 + per-record 白名单 + averageRate 兼容 + legacy 兜底）。
- [ ] 10.3 PR 标签：`ai-assisted`（创建后补打，`gitcode pr edit <n> -R <upstream_owner>/openlibing-cicd --labels ai-assisted`，追加语义保留已有标签）。
- [ ] 10.4 Phase 5 归档：业务 PR 完成或合入后，用户触发归档；spec 三件套（proposal.md / design.md / tasks.md / design-review.html）+ archive.md 落盘到 `openlibing-docs/spec/openlibing-cicd/task_design/winmac-binary-sec-option-scan/`，提 docs PR（分支 `spec/openlibing-cicd/winmac-binary-sec-option-scan`，标题包含 FE 名称，描述关联跨仓 Issue 完整 URL）。
- [ ] 10.5 Phase 5 候选池记录：本次后端 pass-through 重构经验（数据驱动迭代模式、per-record 白名单模式、averageRate Map 值过滤机制）若可复用，记入 `harness-self-evolve` 候选池（`.local/self-evolve/`，不入库）。
