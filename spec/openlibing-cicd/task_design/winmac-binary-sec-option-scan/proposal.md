# winmac-binary-sec-option-scan: 后端 pass-through 重构支持 Windows/macOS 二进制扫描

> FE 需求名称：`安全编译选项插件支持windows和macos的二进制扫描`
> 目标仓：`openlibing-cicd`（openlibing 组织后端仓）
> 流程模式：Full（契约重构 + schema 迁移 + 跨仓协同）
> 开发类型：后端开发（走 `gitcode-dev-workflow` 入口）
> 关联插件仓改动：`security-compilation-options-action` 同 FE、两仓同批交付（详见设计分析文档 §7.1 已决议 v3）

## 需求背景

`security-compilation-options-action` 插件将扩展为三端扫描（ELF/PE/Mach-O），上报 `overviewData` 含自描述字段（`name`/`description`/`scanned` 内联在 `overviewData.options[key]` 中）+ `optionOrder`（展示序数组）+ `fileDetails[].platform`（per-file 单一 elf/pe/macho）+ 新 key（`cfg`/`safeSEH`/`hardenedRuntime` 等 8 个 PE/Mach-O 专属）。`averageRate` 留在 `overviewData.options` 内不迁顶层（与 ELF 脚本字节不变一致），靠后端「Map 值过滤」前向兼容（详见设计分析文档 §2.5.5）。

后端 `openlibing-cicd` 现状：固定迭代 14 项（`SecOptionConstants.ALL_OPTION_KEYS`），在 6 处渲染/导出（概览 `buildOverviewOptions:1064` / 文件详情 `buildFileSecOptionItem:1182` / 概览富化 `enrichOverviewData:1968,2026` / Excel 导出 `:2336,2380`）+ 1 处备案白名单（`validateOptionKeys:1802-1812`）硬编码 14，无法接收新 key；`enrichOverviewData` 对固定 14 缺失项注入 `scanned:false`；`extractScanOptionsFromOverviewData:1341` 用 `ALL_OPTION_KEYS ∩ options` 过滤 `averageRate`。

后端改动定位：**在不改变既有对外行为的前提下，从根上消除 14 项硬编码，改 pass-through（数据驱动）**，使插件上报的任意 key 都能被后端存储/渲染/导出/备案接收。前端仓本次不改、协议先行（`overviewData.options[key]` 自描述，前端后续按 `optionOrder`/`options.keySet()` 迭代即可一次性消除自身 14 项硬编码）。

详细交互协议、字段级 diff、四端拉通总表见设计分析文档 §2.2 / §2.4 / §2.5.4。

## 范围

### 后端（openlibing-cicd）

1. **剔除固定 14 项处理逻辑，改 pass-through（数据驱动）**：
   - 渲染/导出迭代从 `ALL_OPTION_KEYS` 改为 `overviewData.optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 `optionOrder` 时）。
   - `extractScanOptionsFromOverviewData`（`SecOptionScanServiceImpl.java:1341`）：从「`ALL_OPTION_KEYS ∩ options`」改为「`optionOrder` 或 `options.keySet()` 过滤 Map 值」，保留对 `averageRate` 的过滤（标量自动滤掉）。
   - `enrichOverviewData` 对固定 14 注入 `scanned:false` 的逻辑**删除**（`scanned` 由插件显式声明，详见设计分析文档 §7.5）。
   - 备案白名单 `validateOptionKeys`（`:1802-1812`）改 per-record：查 record 的 `overview_data.optionOrder`（或 `options.keySet()` 过滤 Map 值）校验，SQL 安全不降级。

2. **DTO + DB 加 `platform` 列**：
   - `SecOptionScanFileDetailDTO` 新增 `platform` 字段（elf/pe/macho）。
   - DB `ALTER TABLE sec_option_scan_file_detail ADD COLUMN platform varchar(16) AFTER file_name`（唯一 schema 迁移，详见设计分析文档 §2.5.3 ②）。

3. **`averageRate` 前向兼容**：留在 `options` 内（不迁顶层），后端迭代时用 `value instanceof Map` 判定滤掉标量 `averageRate`（详见设计分析文档 §2.5.5）。

4. **filing 衍生字段不变**：`confirmedFiles`/`confirmationCoverage` 渲染时算（从 `sec_option_filing` 表 + `applicableFiles` 计算，append 到 VO，非 pass-through）。

5. **legacy 兜底**：存量 record（无 `optionOrder`、`options[key]` 无 `name`/`description`/`scanned`）展示与今天一致：
   - key 集合回退 `ALL_OPTION_KEYS`（常量保留作 legacy 兜底，不删）。
   - 展示名/描述回退 `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`。
   - 备案白名单按 record `keySet(Map 值)` 校验（legacy 记录天然只有 14 项）。

### 不在本次范围

- 前端仓 `openlibing-cicd-web` 不改（协议先行）。
- 插件仓 `security-compilation-options-action` 改动属「插件开发」链路，走 `gitcode-action-development`，PR/验证/发布独立执行，详见插件仓 spec（同 FE 锚点、跨仓引用本 Issue）。
- `sec_option_scan.py` ELF 脚本字节级不变（插件仓 Linux 链路零回归）。
- `package_download_accessible` 后端计算列不动（详见设计分析文档 §2.5.3 ⑤）。
- 备案表 `sec_option_filing` 零 schema 改动（`option_key` varchar(64) 天然支持任意 key，详见设计分析文档 §2.5.3 ③）。
- `overview_data` 列零 schema 改动（MySQL `json` 类型自动吸收新字段，详见设计分析文档 §2.5.3 ④）。

## 验收标准

- [ ] 概览/文件详情/导出迭代从 `ALL_OPTION_KEYS` 改为 `overviewData.optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 `optionOrder` 时）。
- [ ] `extractScanOptionsFromOverviewData`（`SecOptionScanServiceImpl.java:1341`）改造：从「`ALL_OPTION_KEYS ∩ options`」改为「`optionOrder` 或 `options.keySet()` 过滤 Map 值」，保留 `averageRate` 过滤。
- [ ] `enrichOverviewData` 对固定 14 注入 `scanned:false` 的逻辑删除（`scanned` 由插件显式声明）。
- [ ] 备案白名单 `validateOptionKeys` 改 per-record：查 record 的 `overview_data.optionOrder`/`keySet(Map 值)` 校验（SQL 安全不降级）。
- [ ] `SecOptionScanFileDetailDTO` 新增 `platform` 字段；DB `ALTER TABLE sec_option_scan_file_detail ADD COLUMN platform varchar(16) AFTER file_name`。
- [ ] `confirmedFiles`/`confirmationCoverage` 渲染时算（不变，从 `sec_option_filing` 表 + `applicableFiles`）。
- [ ] legacy 兜底：存量 record（无 `optionOrder`、`options[key]` 无 `name`/`description`/`scanned`）展示与今天一致（name 回退 `SecOptionConstants.OPTION_DISPLAY_NAMES`，key 集回退 `ALL_OPTION_KEYS`）。
- [ ] 存量 318 records / 43458 file_details 回归零破坏（抽样验证，详见设计分析文档 §2.5）。
- [ ] 增量行覆盖率 ≥80%（后端仓普通仓阈值；用 `.agents/scripts/incremental_coverage.py` 实测）。
- [ ] 关联 Issue：Refs openlibing/security-compilation-options-action#76（跨仓，完整 URL：https://gitcode.com/openlibing/security-compilation-options-action/issues/76）。

## 关联 Issue

- 跨仓引用：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
- 关联关键词：`Refs`（仅引用、不自动关闭；Issue 关闭时机为 beta 验收通过而非代码合入）
