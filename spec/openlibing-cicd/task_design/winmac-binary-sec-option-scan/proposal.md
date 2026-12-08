# Proposal: winmac-binary-sec-option-scan（openlibing-cicd 后端 v6 终稿）

> 仓库：`openlibing-cicd`（后端，Full 模式）
> FE 需求名称：`安全编译选项插件支持windows和macos的二进制扫描`
> 跨仓 Issue：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> change-name：`winmac-binary-sec-option-scan`
> 版本：v6 终稿（累积 v3 架构 + v4 互斥 key + v5 行业 name + option.platform + v6 去 notarization + N/A 补齐 + 导出平台属性/标红）
> 权威设计：`/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md` §2.8（v6）/ §2.7（v5）/ §2.6（v4）/ §2.2（协议）/ §2.5（DB schema）

---

## 1. 背景

### 1.1 插件侧扩三端（v6 终稿）

`security-compilation-options-action` 当前仅支持 ELF（Linux）二进制安全编译选项扫描，固定 14 项检测 key。本需求在插件层新增 Windows（PE）与 macOS（Mach-O）二进制检测能力，由 Node.js 编排层做平台分类、`sec_option_scan_winmac.py`（lief）做 PE/Mach-O 解析，ELF 链路（`sec_option_scan.py` + pyelftools）字节级不变。

经 v4 → v5 → v6 三轮用户决策，插件产出目录收敛为 **29 key（ELF 14 + PE 8 + Mach-O 7，去 notarization）**，全部 distinct（无跨平台 key 共享），每个 option 内联 `platform` 属性（elf/pe/macho），`name` 取行业标准命名（SSP/RPATH/DEP/ASLR/PIE/STRIP/FORTIFY 等，可跨平台同名）。

### 1.2 后端侧 pass-through 重构（v3 决策）

后端 `openlibing-cicd` 当前在 6 处渲染/导出 + 1 处备案白名单硬编码迭代 `SecOptionConstants.ALL_OPTION_KEYS`（固定 14 项），新 key 无法进入概览/文件详情/导出/备案，存在「数据沉睡」风险。本需求按 v3 决策**剔除固定 14 项处理逻辑、改为 pass-through 数据驱动**：后端迭代插件上报的 `overviewData.optionOrder`（或 `options.keySet()` 过滤 Map 值），插件字段（`name`/`description`/`platform`/`scanned`/`totalFiles`/`applicableFiles`/`yesCount`/`rate`）原样透传；filing 衍生字段（`confirmedFiles`/`confirmationCoverage`）仍由后端渲染时计算。

### 1.3 v6 对后端的增量影响

v6 在 v5（option.platform + 行业 name）基础上对后端提出 4 点增量：

1. **去 notarization**：optionOrder 29 key（Mach-O 7），后端迭代容忍任意 key 集，无需硬编码 29。
2. **文件详情不补 UNSCANNED**：插件 Node.js 合并层已把每文件 options 补齐为全 29 key（非本平台 key = N/A），后端 `buildFileSecOptionItem` 不再补 `UNSCANNED`，直接渲染。
3. **导出 Sheet1 加选项 platform 列**：`buildOptionRows`（`:2336`）每选项行新增 `platform`（取 `overviewData.options[key].platform`）。
4. **导出 Sheet2 加文件 platform 列 + 29 列平铺 + NO 标红**：`buildFileResultRows`（`:2380`）新增文件 `platform` 列，选项列从固定 14 列改为按 `optionOrder` 平铺 29 列，NO 值单元格标红（POI/XSSF 红色字体或填充，复用现有 `resolveFileCellColor` 的 COLOR_RED 机制）。

---

## 2. 范围

### 2.1 in scope（后端 openlibing-cicd）

| #   | 改造点                                                                             | 文件:行                                                                   | v6 要点                                                                            |
| --- | ---------------------------------------------------------------------------------- | ------------------------------------------------------------------------- | ---------------------------------------------------------------------------------- |
| 1   | DTO `SecOptionScanReportDTO.SecOptionFileDetailDTO` 加 `platform`                  | `SecOptionScanReportDTO.java:172`                                         | 透传插件 `fileDetails[].platform`（elf/pe/macho）                                  |
| 2   | Entity `SecOptionScanFileDetailEntity` 加 `platform` 字段                          | `SecOptionScanFileDetailEntity.java`                                      | `@TableField("platform")`，落库                                                    |
| 3   | DB migration：`sec_option_scan_file_detail` ADD COLUMN `platform`                  | SQL migration                                                             | `varchar(16) DEFAULT NULL AFTER file_name`，净迁移 1 列                            |
| 4   | VO `SecOptionOverviewVO.OverviewOption` 加 `platform`/`name`/`description`         | `SecOptionOverviewVO.java:228`                                            | pass-through 透传插件元数据                                                        |
| 5   | VO `SecOptionFileDetailVO.FileSecOptionItem` 加 `platform`                         | `SecOptionFileDetailVO.java:122`                                          | 透传文件平台                                                                       |
| 6   | `buildOverviewOptions`（`:1064`）改数据驱动                                        | `SecOptionScanServiceImpl.java:1064`                                      | 迭代 `optionOrder`/Map 值，透传 `name`/`description`/`platform`/`scanned`          |
| 7   | `buildFileSecOptionItem`（`:1182`）不补 UNSCANNED                                  | `SecOptionScanServiceImpl.java:1182`                                      | 插件已全补 N/A，后端直接渲染 + 透传 `platform`                                     |
| 8   | `extractScanOptionsFromOverviewData`（`:1341`）改数据驱动                          | `SecOptionScanServiceImpl.java:1341`                                      | 迭代 `optionOrder`/Map 值过滤 `averageRate`                                        |
| 9   | `enrichOverviewData`（`:1968`）+ `computeFilingCoverage`（`:2026`）改数据驱动      | `SecOptionScanServiceImpl.java:1968,2026`                                 | 删除对固定 14 注入 `scanned:false`；迭代 `optionOrder`/Map 值                      |
| 10  | `validateOptionKeys`（`:1802`）改 per-record 白名单                                | `SecOptionScanServiceImpl.java:1802`                                      | 按 record `optionOrder`/keySet 校验，server-side 权威                              |
| 11  | 导出 Sheet1 `buildOptionRows`（`:2336`）加 platform 列                             | `SecOptionScanServiceImpl.java:2336` + `SecOptionOptionExcelRow.java`     | 每选项行新增 `platform`（取 `options[key].platform`）                              |
| 12  | 导出 Sheet2 `buildFileResultRows`（`:2380`）加 file platform + 29 列平铺 + NO 标红 | `SecOptionScanServiceImpl.java:2380` + `SecOptionFileResultExcelRow.java` | 文件 platform 列 + 按 `optionOrder` 平铺 29 列 + NO 单元格红字体/填充              |
| 13  | legacy 兜底                                                                        | `SecOptionConstants.java`                                                 | 14 ELF key + `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS` 保留作 legacy 回退，不删 |

### 2.2 out of scope

- 插件仓 `security-compilation-options-action` 改动（走插件开发链路，独立 PR）。
- 前端仓 `openlibing-cicd-web` 改动（本次不改，协议先行；前端后续按 `overviewData.options.keySet()` 迭代）。
- ELF 脚本 `sec_option_scan.py` 字节级不变。
- `sec_option_scan_record` 表 schema 零变化（`overview_data` json 列吸收新字段）。
- `sec_option_filing` 表 schema 零变化（`option_key` varchar(64) 天然支持任意 key）。
- `averageRate` 位置不变（留 `options` 内，靠 Map 值过滤兼容）。

---

## 3. 验收标准

### 3.1 功能验收

1. **[上报]** 插件上报含 29 key 的 `overviewData.options`（每 key 8 字段含 `platform`）+ `fileDetails[].platform`（elf/pe/macho）+ `fileDetails[].options` 全 29 key 补齐（非本平台 key = N/A）时，后端 `POST /sec-option/report` 正常接收、存储、落库 `platform` 列。
2. **[概览]** 概览接口返回 `overviewData[].name`/`description`/`platform`/`scanned`/`totalFiles`/`applicableFiles`/`yesCount`/`rate` 8 字段（pass-through），`confirmedFiles`/`confirmationCoverage` 由后端计算 append；列序按 `optionOrder` 29 key。
3. **[文件详情]** 文件详情接口返回 `fileDetails[].platform` + `rawOptions` 全 29 key（插件已补 N/A，后端不补 UNSCANNED）；`options`（已备案项）仅保留已扫描且非 N/A 的项标记 FILED。
4. **[导出 Sheet1]** 导出 Excel Sheet1「扫描概述」每选项行含 `platform` 列（elf/pe/macho，取 `options[key].platform`），列序按 `optionOrder` 29 key。
5. **[导出 Sheet2]** 导出 Excel Sheet2「文件扫描结果」含文件 `platform` 列 + 29 选项列平铺（按 `optionOrder`）+ NO 值单元格红色字体/填充（POI/XSSF）；YES 正常色、N/A 灰色。
6. **[备案白名单]** 备案写入/查询/备案人名单接口的 `optionKey` 校验改为按 record `optionOrder`/keySet（Map 值）校验；29 key 内合法、30+ key（含 notarization）或任意字符串拒绝。
7. **[averageRate 兼容]** `averageRate` 留在 `options` 内（标量），后端迭代 `options` 作 option 项时通过「Map 值过滤」滤掉，不影响概览/文件详情/导出/备案迭代。

### 3.2 存量回归验收

8. **[legacy record 渲染]** 历史 record（`overviewData.options[key]` 仅 4 字段、无 `name`/`description`/`platform`/`scanned`、`averageRate` 混入 options、无 `optionOrder`）渲染时：key 集合回退 `SecOptionConstants.ALL_OPTION_KEYS` 14 项顺序；展示名/描述回退 `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`；`scanned` 按 `det.isEmpty()` 推断；与今天展示一致（零回归）。
9. **[legacy file_detail 渲染]** 历史 `sec_option_scan_file_detail`（`platform` 列为 NULL、`raw_options` 仅 14 ELF key）渲染时：`platform` 透传 NULL（前端按空处理）；`rawOptions` 按 `ALL_OPTION_KEYS` 14 key 渲染，legacy 数据本就全 14 key 命中 YES/NO/N/A，无缺失需补齐；与今天展示一致（零回归）。
10. **[备案 legacy]** 历史 record 备案白名单按 record `optionOrder`/keySet 校验（legacy record 即 14 ELF key），与今天一致。

### 3.3 跨仓协同

- **关联 Issue**：Refs https://gitcode.com/openlibing/security-compilation-options-action/issues/76（跨仓，FE 唯一 Issue）。
- **协议锚点**：本仓 design.md §6（API 接口设计）与插件仓 design.md 均引用 §2.2 协议（`overviewData.options[key]` 自描述 8 字段 + `fileDetails[].platform` per-file），协议两端同构。
- **交付顺序**：后端 pass-through 重构可先行或与插件同批 PR 互引；插件 winmac 脚本依赖后端接收能力。

---

## 4. 风险与依赖

| 风险                                                                 | 缓解                                                                                                           |
| -------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| 后端重构回归面大（6 处渲染 + 1 处白名单 + 导出 VO 结构变化）         | legacy 兜底常量保留；单测覆盖 29 key + legacy 14 回退 + 文件全 29 N/A + 导出 platform/标红                     |
| 导出 VO 从固定 14 列改为 29 列平铺（EasyExcel 注解模式不适用动态列） | 改用动态表头写入（POI/XSSF 直接写 Cell）或扩展 VO 为 29 字段；NO 标红复用现有 `resolveFileCellColor` COLOR_RED |
| `averageRate` 留 options 内可能被误迭代                              | Map 值过滤一行判定（`value instanceof Map`），四象限兼容（§2.5.5）                                             |
| per-record 白名单需反查 record `overviewData`                        | `validateOptionKeys` 改为接收 record 的 optionOrder/keySet，server-side 权威，SQL 安全不降级                   |
| 跨仓 Issue 关联                                                      | PR 描述用 `Refs` + 完整 URL（不自动关闭，FE Issue 关闭时机为 beta 验收通过）                                   |

---

## 5. 关联

- 权威设计文档：`/home/xuezh1679/.opencode/plan/sec-option-windows-macos-analysis.md`（§2.8 v6 / §2.7 v5 / §2.6 v4 / §2.2 协议 / §2.5 DB schema / §2.5.5 averageRate 兼容）
- 跨仓 Issue：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
- 同期插件仓 spec：`openlibing-docs/spec/security-compilation-options-action/task_design/winmac-binary-sec-option-scan/`（插件开发链路）
- 本仓 design.md / tasks.md / design-review.html：同目录
