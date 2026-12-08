# Proposal: 安全编译选项插件支持windows和macos的二进制扫描（后端 v4）

> FE 需求名称：安全编译选项插件支持windows和macos的二进制扫描
> 业务 Issue（跨仓引用）：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> 仓库：openlibing-cicd（后端开发，Full 模式）
> change-name：winmac-binary-sec-option-scan
> spec 版本：v4（驳回复用 key，各平台独立 key）
> 权威设计源：`sec-option-windows-macos-analysis.md` §2.6（v4 目录，取代 §2.3）、§2.2（协议自描述）、§2.5（DB 拉通）、§2.5.5（averageRate 兼容）

## 1. 背景与现状

`security-compilation-options-action` 插件当前仅扫描 ELF（Linux）二进制，固定产出 14 项安全编译选项 key（`bindNow / nx / pic / pie / relro / sp / rpath / fortify / ftrapv / strip / aslr / fvisibility / fstackCheck / stackClash`）。后端 `openlibing-cicd` 在 `SecOptionScanServiceImpl` 与 `SecOptionConstants` 中把这 14 key 作为**编译期常量**写死，6 处渲染/导出 + 1 处备案白名单全部迭代 `ALL_OPTION_KEYS`，形成「插件 / 后端 / 前端」三仓锁死。

本次需求要求插件**扩三端**（ELF + Windows PE + macOS Mach-O）。后端须配合进行 pass-through 重构，使后端不再依赖固定 key 集合，从而把三仓锁死降为两仓（插件 + 后端同批交付），前端协议先行不改。

### 1.1 v4 决策：驳回复用 key，各平台独立 key

计划文档 §2.6（用户决策，2026-12-08）驳回 v3 的「语义复用」路线，改为：**30 key 全部 distinct，每 key 仅属一平台，无跨平台 key 共享**。

| 平台                       | key 数 | key 列表（原生）                                                                                                                                                                                                                                                           |
| -------------------------- | ------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ELF（platform="elf"）      | 14     | `bindNow nx pic pie relro sp rpath fortify ftrapv strip aslr fvisibility fstackCheck stackClash`（不变，ELF 原生）                                                                                                                                                         |
| PE（platform="pe"）        | 8      | `dep dynamicBase highEntropyASLR cfg safeSEH gs authenticode peStrip`（**PE 原生，不复用 ELF**：DEP→`dep` 非 `nx`、DYNAMICBASE→`dynamicBase` 非 `pie`、/GS→`gs` 非 `sp`、调试剥离→`peStrip` 非 `strip`）                                                                   |
| Mach-O（platform="macho"） | 8      | `mhPie stackCanary machoFortify machoStrip hardenedRuntime libraryValidation restrict notarization`（**Mach-O 原生，不复用 ELF**：MH_PIE→`mhPie` 非 `pie`、栈金丝雀→`stackCanary` 非 `sp`、_FORTIFY_SOURCE→`machoFortify` 非 `fortify`、符号剥离→`machoStrip` 非 `strip`） |

**v4 对后端的影响**：后端 pass-through 重构逻辑**不变**——后端数据驱动迭代 `optionOrder`（30 key 序）或 `options.keySet()` 过滤 Map 值，容忍任意 key 集。v4 只是 key 集从 v3 的 22 变 30、无跨平台复用；后端零额外逻辑改动。

## 2. 范围（本次后端改动）

### 2.1 在范围内

1. **pass-through 重构**：剔除 `SecOptionScanServiceImpl` 中对 `SecOptionConstants.ALL_OPTION_KEYS` 的固定 14 项迭代（6 处渲染/导出 + `extractScanOptionsFromOverviewData` + `computeFilingCoverage`），改为数据驱动：迭代 `overviewData.optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 optionOrder 时，过滤标量 `averageRate` 等）。
2. **schema 迁移 1 列**：`sec_option_scan_file_detail` ADD COLUMN `platform varchar(16) DEFAULT NULL`（elf/pe/macho），接收插件 `fileDetails[].platform` per-file 字段。
3. **DTO/Entity/VO 字段扩展**：
   - `SecOptionScanReportDTO` + fileDetail 子结构接收 `platform`；
   - `SecOptionScanFileDetailEntity` 加 `platform` 字段；
   - `SecOptionOverviewVO.OverviewOption` 加 `name`/`description`（插件 pass-through）。
4. **per-record 白名单**：`validateOptionKeys`（`saveFiling` / `listFiling` / `listFilers` 三调用点）从「全局 14」改为「按 record 的 `overviewData.optionOrder` 或 `options.keySet()` 过滤 Map 值校验」，server-side 权威、SQL 安全不降级。
5. **`enrichOverviewData` 删除注入逻辑**：原本对固定 14 注入 `scanned:false`，改为插件显式声明 `scanned`（A 方案）；后端不推断、不注入。
6. **averageRate 前向兼容**：`averageRate` 留在 `overviewData.options` 内（不迁顶层），后端迭代时通过「Map 值过滤」自动滤掉标量 `averageRate`（§2.5.5）。
7. **legacy 兜底**：`SecOptionConstants`（14 ELF key + `OPTION_DISPLAY_NAMES` + `OPTION_DESCRIPTIONS`）保留作 legacy 兜底常量，**不删**——历史 record（无 `optionOrder` / 无 `name`/`description`）回退此常量决定顺序与展示名。

### 2.2 不在范围内

- **插件仓改动**（`security-compilation-options-action`）：属「插件开发」交付链路，走 `gitcode-action-development`（P0-P5 + Phase 4.5），与本后端仓拆分两条 PR。
- **前端仓改动**（`openlibing-cicd-web`）：本次协议先行，前端不改；后续按 `overviewData.optionOrder` 迭代即可一次性消除自身 14 项硬编码。
- **`overview_data` schema 迁移**：`overview_data` 是 MySQL `json` 类型，新增 `name`/`description`/`scanned`/`optionOrder`/保留 `averageRate` 全为 JSON 结构变化，json 列自动吸收，零迁移。
- **`sec_option_filing` schema 迁移**：`option_key` varchar(64) + `filing_key_hash`（SHA-256 含 optionKey）天然支持任意 key，零迁移；14 项限制纯应用层。

## 3. 验收标准

- [ ] **AC-1（schema 迁移）**：`sec_option_scan_file_detail` 已执行 `ADD COLUMN platform varchar(16) DEFAULT NULL COMMENT '文件平台 elf/pe/macho（插件魔数判定）' AFTER file_name`；`SHOW CREATE TABLE` 确认列存在；`SecOptionScanFileDetailEntity` `@TableField("platform") private String platform` 已加。
- [ ] **AC-2（DTO/VO 字段）**：`SecOptionScanReportDTO` 的 fileDetail 子结构与 `SecOptionScanFileDetailEntity` 接收 `platform`；`SecOptionOverviewVO.OverviewOption` 增加 `name`/`description` 字段，渲染时 pass-through 自 `overviewData.options[key].name/description`。
- [ ] **AC-3（buildOverviewOptions 数据驱动）**：`SecOptionScanServiceImpl:1064` 不再迭代 `ALL_OPTION_KEYS`，改为迭代 `optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 optionOrder 时），每 key 取 `name/description/scanned/totalFiles/applicableFiles/yesCount/rate`；`confirmedFiles/confirmationCoverage` 仍按 `filingStats` 渲染时算。
- [ ] **AC-4（buildFileSecOptionItem per-record）**：`SecOptionScanServiceImpl:1182` 不再迭代 `ALL_OPTION_KEYS` 补 `UNSCANNED`；改为按 record 的 `optionOrder`/`options.keySet()` 迭代列，缺失 key 补 `UNSCANNED`；`platform` 字段 pass-through 进入 fileDetail VO。
- [ ] **AC-5（Excel 导出动态列）**：`SecOptionScanServiceImpl:2336, :2380` 不再迭代 `ALL_OPTION_KEYS` 固定列；Sheet1/Sheet2 列名/列数按 record 的 `optionOrder`（或 keyset）动态生成，列名取 `overviewData.options[key].name`，缺失回退 `OPTION_DISPLAY_NAMES`。
- [ ] **AC-6（extractScanOptionsFromOverviewData）**：`SecOptionScanServiceImpl:1341` 不再用 `ALL_OPTION_KEYS ∩ options`；改为迭代 `optionOrder`（有则）或 `options.keySet()` 过滤 Map 值，自动滤掉 `averageRate` 等标量；返回逗号分隔的实际扫描 key 列表。
- [ ] **AC-7（enrichOverviewData 删除注入）**：`SecOptionScanServiceImpl:1961-1989` 删除对固定 14 注入 `scanned:false` 的逻辑；`scanned` 由插件显式上报，后端不推断。`computeFilingCoverage:2021-2026` 同步改为按 flat overview 的实际 key 集（过滤 Map 值）累加 `applicableFiles`。
- [ ] **AC-8（validateOptionKeys per-record）**：`SecOptionScanServiceImpl:1802-1812` 不再用 `ALL_OPTION_KEYS.contains(key)`；改为按 record 的 `optionOrder`/`options.keySet()` 过滤 Map 值生成的 `Set<String>` 校验；`saveFiling:1422` / `listFiling:1625` / `listFilers:1832` 三调用点传入 record 上下文，server-side 权威、SQL 安全不降级。
- [ ] **AC-9（存量回归）**：BETA 环境存量 318 records / 43458 file_details（实测，§2.5.2）回归通过——概览渲染（顺序按 legacy `ALL_OPTION_KEYS` 兜底）、文件详情（`UNSCANNED` 补全逻辑保留）、Excel 导出（动态列对 legacy record 仍 14 列）、备案白名单（按 record 的 14 key 校验）、averageRate 自动滤过不进迭代；新 record（v4 30 key）渲染正常。
- [ ] **AC-10（legacy 兜底）**：历史 record（`overview_data.options[key]` 只有 `{yesCount,applicableFiles,rate}`、无 `name/description/scanned/optionOrder`）展示与今天完全一致——`optionOrder` 缺失回退 `ALL_OPTION_KEYS` 顺序、`name/description` 缺失回退 `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`；`SecOptionConstants` 保留作 legacy 兜底，不删。

> **关联 Issue（跨仓引用完整 URL）**：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> 本后端 PR 描述将以 `Refs https://gitcode.com/openlibing/security-compilation-options-action/issues/76` 关联跨仓 Issue（**不使用 `Fixes`**——Issue 关闭时机是 beta 验收通过而非代码合入；多 PR 关联同一 Issue 时 `Fixes` 会被先合入 PR 误关）。
