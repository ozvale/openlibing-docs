# winmac-binary-sec-option-scan 后端 pass-through 重构 技术设计

> 单仓 Full 模式（后端契约重构 + schema 迁移 + 跨仓协同）。涉及 `openlibing-cicd`（后端，本次改动主体）+ `security-compilation-options-action`（插件，同 FE 两仓同批、独立 PR 链路）。前端 `openlibing-cicd-web` 本次不改、协议先行。
> 设计决策、交互协议、字段级 diff、BETA DB schema 实测、四端拉通总表均见设计分析文档（`sec-option-windows-macos-analysis.md`）§2.x，本 design.md 引用时用「详见设计分析文档 §2.x」+ 摘要。
> 契约锚口 = §2.2 交互协议（插件→后端 = 后端→前端，自描述、同构）。

## 1. 方案设计

### 1.1 核心思路

后端从根上消除 `SecOptionConstants.ALL_OPTION_KEYS`（固定 14 项）的硬编码迭代，改为 **pass-through（数据驱动）**：

- **渲染/导出/白名单迭代源**：从 `ALL_OPTION_KEYS` 改为 `overviewData.optionOrder`（有则）或 `overviewData.options.keySet()` 过滤 Map 值（无 `optionOrder` 时）。
- **展示元数据源**：`name`/`description`/`scanned` 从 `overviewData.options[key]` 取（插件自描述上报），缺则回退 `SecOptionConstants`（legacy 兜底）。
- **`scanned` 归属**：插件显式声明（§7.5 A 方案），后端 `enrichOverviewData` 对固定 14 注入 `scanned:false` 的逻辑删除（数据驱动最后一点依赖消除）。
- **备案白名单**：从「全局 14」改为「按 record 的 `overview_data.optionOrder`/`keySet(Map 值)` 校验」（per-record、server-side 权威，SQL 安全不降级）。
- **`averageRate` 前向兼容**：留在 `options` 内不迁顶层（与 ELF 脚本字节不变一致），后端迭代时用 `value instanceof Map` 判定滤掉标量（详见设计分析文档 §2.5.5）。
- **DTO + DB 加 `platform`**：`SecOptionScanFileDetailDTO` 新增 `platform` 字段；DB `sec_option_scan_file_detail` 加 1 列 `platform varchar(16)`（唯一 schema 迁移，详见设计分析文档 §2.5.3 ②）。
- **filing 衍生字段不变**：`confirmedFiles`/`confirmationCoverage` 渲染时算（从 `sec_option_filing` 表 + `applicableFiles` 计算，append 到 VO，非 pass-through）。

### 1.2 改造点定位（剔除固定 14 项的 7 处）

详见设计分析文档 §3.2「各环节通用 vs 固定 14 判定」+ §2.2「后端 pass-through 行为」表。

| 现有逻辑（剔除）                                                                       | 替代（数据驱动）                                                                                                   | 影响 file:line                                              |
| -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------- |
| `ALL_OPTION_KEYS` 迭代                                                                 | 迭代 `overviewData.optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 `optionOrder` 时）                    | `:1064, :1182, :1968, :2026, :2336, :2380`                  |
| `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS` 查表                                      | 从 `overviewData.options[key].name`/`description` 取；缺则回退 `SecOptionConstants`（legacy 兜底）                 | `SecOptionConstants.java:62-97`（保留作 legacy 兜底，不删） |
| `enrichOverviewData` 对固定 14 注入 `scanned:false`                                    | **删除**（插件显式发 `scanned`，后端不推断、不注入）                                                               | `:1968, :2026`                                              |
| `validateOptionKeys` 全局 14 白名单                                                    | 查 record 的 `overview_data.optionOrder`/`keySet(Map 值)` 校验（per-record、server-side 权威）                     | `:1802-1812`                                                |
| `extractScanOptionsFromOverviewData` 用 `ALL_OPTION_KEYS ∩ options` 过滤 `averageRate` | 改为迭代 `optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 `optionOrder` 时），`averageRate` 标量自动滤掉 | `:1341, :1354`                                              |
| 存储 blob                                                                              | **不变**——`overviewData` blob 已含新字段，零 schema 变化                                                           | `SecOptionScanRecordEntity` 无需改                          |
| `confirmedFiles`/`confirmationCoverage` 计算                                           | **不变**——后端渲染时从 `sec_option_filing` 表 + 存储的 `applicableFiles` 计算，append 到 VO                        | `:1082-1089`（保留）                                        |

### 1.3 跨仓协同（两仓同批，详见设计分析文档 §7.1 已决议 v3）

| 仓                                            | 改动链路                                                         | PR/验证/发布       |
| --------------------------------------------- | ---------------------------------------------------------------- | ------------------ |
| `security-compilation-options-action`（插件） | 插件开发（`gitcode-action-development` 入口，P0-P5 + Phase 4.5） | 独立 PR + tag 发版 |
| `openlibing-cicd`（后端，本 spec）            | 后端开发（`gitcode-dev-workflow` 入口，Full 模式）               | 独立 PR            |
| `openlibing-cicd-web`（前端）                 | 本次不改、协议先行                                               | 无                 |

两仓共享同一 FE 需求锚点（`安全编译选项插件支持windows和macos的二进制扫描`）+ 同一 Issue（跨仓引用 `security-compilation-options-action#76`）。契约锚口 = §2.2 协议。建议后端 pass-through 重构（含 legacy 兜底）先行或同批 PR 互引，因插件新格式上报依赖后端接收能力。

### 1.4 关键架构决策（详见设计分析文档 §2 row #4 + §2.2 + §2.5.3 + §7.5）

| 决策点              | 选择                                                                              | 理由                                                                                                           |
| ------------------- | --------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| 后端契约            | pass-through（剔除固定 14，数据驱动迭代）                                         | 从根上消除三仓锁死，新 key 即时降级可见，前端跟进非阻断                                                        |
| 展示元数据归属      | 插件自描述上报（`name`/`description`/`scanned` 内联 `overviewData.options[key]`） | 插件是「有哪些 key、怎么展示」的唯一真源                                                                       |
| `platform` 字段位置 | 只在 `fileDetails[].platform`（per-file 单一）                                    | 聚合层跨文件、混合 record 时歧义                                                                               |
| `optionOrder` 引入  | 插件按期望展示序给出数组                                                          | MySQL `json` 列不保序（详见 §2.5.3 ①），列序由 `optionOrder` 决定而非 JSON key 顺序                            |
| `averageRate` 位置  | 留在 `options` 内（不迁顶层）                                                     | ELF 脚本字节不变（§2 row #3），靠后端 Map 值过滤前向兼容（§2.5.5）                                             |
| `scanned` 归属      | 插件显式声明（A 方案）                                                            | 后端不推断、不注入，数据驱动最后一点依赖消除（§7.5）                                                           |
| 备案白名单          | per-record 校验（按 record `optionOrder`/`keySet(Map 值)`）                       | server-side 权威，SQL 安全不降级                                                                               |
| legacy 兜底         | `SecOptionConstants` 常量保留作兜底（不删）                                       | 存量 record 无 `optionOrder`/`name`/`description`，回退常量保持展示一致                                        |
| schema 迁移范围     | 仅 `sec_option_scan_file_detail` ADD `platform` 1 列                              | `overview_data` json 自动吸收新字段；`sec_option_filing.option_key` varchar(64) 天然支持任意 key（§2.5.3 ②③④） |

## 2. 实现逻辑设计

### 2.1 概览渲染 `buildOverviewOptions`（`:1064`）

迭代源从 `ALL_OPTION_KEYS` 改为：

1. 优先 `overviewData.optionOrder`（数组，保序）。
2. 无 `optionOrder` 时回退 `overviewData.options.keySet()` 过滤 Map 值（`value instanceof Map`，滤掉 `averageRate` 等标量）。

每个 option 项的展示元数据：

- `name`：从 `overviewData.options[key].name` 取；缺则回退 `SecOptionConstants.OPTION_DISPLAY_NAMES.get(key)`（legacy 兜底）。
- `description`：同上回退 `OPTION_DESCRIPTIONS`。
- `scanned`：从 `overviewData.options[key].scanned` 取；缺则视为 `false`（legacy 记录兼容，与历史展示一致）。
- 统计字段 `totalFiles`/`applicableFiles`/`yesCount`/`rate`：从 `overviewData.options[key]` 取（既有逻辑）。
- `confirmedFiles`/`confirmationCoverage`：渲染时算（详见 §2.6）。

### 2.2 文件详情渲染 `buildFileSecOptionItem`（`:1182`）

迭代源同 §2.1（`optionOrder` 或 `options.keySet()` 过滤 Map 值）。`fileDetails[].rawOptions[key]` 缺失补 `UNSCANNED`（既有语义保留，对 absent key 统一标识）。新增 `platform` 字段从 `SecOptionScanFileDetailDTO.platform` 透传到 VO。

### 2.3 导出 Excel（`:2336, :2380`）

Sheet1/Sheet2 列动态：迭代 `optionOrder`（或 `options.keySet()` 过滤 Map 值）生成列，列名取 `overviewData.options[key].name`（缺则回退 `OPTION_DISPLAY_NAMES`）。与固定 14 列同量级（详见 §5 性能设计）。

### 2.4 `extractScanOptionsFromOverviewData`（`:1341`）

从「`ALL_OPTION_KEYS ∩ options`」改为：

1. 优先迭代 `overviewData.optionOrder`。
2. 无 `optionOrder` 时迭代 `options.keySet()` 过滤 Map 值（`value instanceof Map`，滤掉 `averageRate`）。
3. 保留对 `averageRate` 的过滤（标量自动滤掉，前向兼容矩阵详见设计分析文档 §2.5.5）。

### 2.5 `enrichOverviewData`（`:1968, :2026`）

对固定 14 注入 `scanned:false` 的逻辑**删除**（`scanned` 由插件显式声明，§7.5 A 方案）。其他富化逻辑（如统计字段补全）保留。

### 2.6 备案白名单 `validateOptionKeys`（`:1802-1812`）+ 衍生字段计算

**`validateOptionKeys` 改 per-record**：

1. 查 record 的 `overview_data`（JSON 解析）。
2. 取 `optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 `optionOrder` 时）作为合法 key 集。
3. 校验请求的 `optionKey` ∈ 合法 key 集；不在则拒绝（语义同今天「扫描项不在合法范围」，但合法集从 record 来而非全局 14）。
4. SQL 安全不降级：`optionKey` 仍经 server-side 校验后才进查询（参数化），`optionOrder`/`keySet` 来自存储 blob（server-side 权威，非客户端直传）。

**`confirmedFiles`/`confirmationCoverage` 不变**（`:1082-1089`）：渲染时从 `sec_option_filing` 表 + 存储的 `applicableFiles` 计算，append 到 VO（非 pass-through，filing 数据只在后端侧）。

### 2.7 legacy 兜底分支（统一逻辑、不分新老）

| 字段                 | 新 record（有 `optionOrder`/`name`/`description`/`scanned`） | legacy record（无）                                |
| -------------------- | ------------------------------------------------------------ | -------------------------------------------------- |
| key 集合             | 迭代 `optionOrder`                                           | 回退 `ALL_OPTION_KEYS`（常量保留作兜底）           |
| `name`/`description` | 从 `options[key].name`/`description` 取                      | 回退 `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`  |
| `scanned`            | 从 `options[key].scanned` 取                                 | 视为 `false`（与历史展示一致）                     |
| 备案白名单           | 按 record `optionOrder` 校验                                 | 按 record `keySet(Map 值)` 校验（legacy 即 14 项） |

详见设计分析文档 §2.2「向后兼容（历史数据）」。

## 3. 类设计

| 类                                     | 路径                      | 改动                                                                                                                                                                                                                                                                                                             |
| -------------------------------------- | ------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SecOptionScanServiceImpl`             | business/service/impl     | 改造：`buildOverviewOptions`（`:1064`）迭代 `optionOrder`/Map 值；`buildFileSecOptionItem`（`:1182`）同；导出（`:2336,2380`）动态列；`extractScanOptionsFromOverviewData`（`:1341`）迭代改造；`enrichOverviewData`（`:1968,2026`）注入逻辑删；`validateOptionKeys`（`:1802-1812`）改 per-record；legacy 兜底分支 |
| `SecOptionScanFileDetailDTO`           | dto/secoption             | 新增 `platform` 字段（elf/pe/macho，String）                                                                                                                                                                                                                                                                     |
| `SecOptionScanReportDTO`               | dto/secoption             | `overviewData` Map 不变（json 吸收 `optionOrder`/`name`/`description`/`scanned`/`averageRate` 等新字段）；`fileDetails` List 元素已含 `platform`（随 DTO 改）                                                                                                                                                    |
| `SecOptionScanFileDetailEntity`        | business/entity/secoption | 新增 `platform` 字段（对应 DB 列）                                                                                                                                                                                                                                                                               |
| `SecOptionScanFileDetailMapper`(+.xml) | business/mapper           | INSERT/SELECT 含 `platform` 列                                                                                                                                                                                                                                                                                   |
| `SecOptionConstants`                   | common/constants          | **保留作 legacy 兜底，不删**（`ALL_OPTION_KEYS`/`OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS` 用于存量 record 回退）                                                                                                                                                                                              |
| `BuildArtifactController`              | business/controller       | **不变**（`reportSecOptionScan` 透传 DTO，Map 通用接收）                                                                                                                                                                                                                                                         |
| Liquibase changeSet                    | resources/db/changelog    | 新增 `sec_option_scan_file_detail.platform` 列（按仓内既有迁移规范命名）                                                                                                                                                                                                                                         |

> DTO/VO 改动遵循「数据驱动」：概览 VO 的 `OverviewOption` 不再固定 14 列，改为从 `overviewData.options[key]` 取（Map 结构透传）；文件详情 VO 同理。前端本次不改，VO 字段集对前端透明扩展。

## 4. 数据模型设计

### 4.1 `sec_option_scan_record`（概览记录，零 schema 改动）

`overview_data` 为 MySQL 原生 `json` 类型，自动吸收新字段（详见设计分析文档 §2.5.3 ④）：

- 新增 per-option 字段：`name`/`description`/`scanned`（内联在 `options[key]` 中）。
- 新增顶层字段：`optionOrder: [key...]`（展示序数组，解决 MySQL json 不保序问题，§2.5.3 ①）。
- 保留：`averageRate`（留在 `options` 内，不迁顶层，§2.5.5）、`failedCount`/`failedFiles`（Python 既有，§2.5.2 补遗漏）、`totalScannedFiles`。
- `options[key]` 字段集：`{name, description, scanned, totalFiles, applicableFiles, yesCount, rate}`（7 字段，新增 3）。

实测表结构详见设计分析文档 §2.5.1。

### 4.2 `sec_option_scan_file_detail`（文件明细，唯一 schema 迁移）

```sql
ALTER TABLE sec_option_scan_file_detail
  ADD COLUMN platform varchar(16) DEFAULT NULL COMMENT '文件平台 elf/pe/macho（插件魔数判定）'
  AFTER file_name;
```

- `platform` varchar(16)：限定长度，存 elf/pe/macho 三值（per-file 单一）。
- `options`/`raw_options` 两列不变（仍纯 key→value，不污染数据驱动迭代）。
- 不塞进 `raw_options` JSON 的原因：后端迭代 `raw_options.keySet()` 期望全是 option key，platform 混入会污染迭代（详见设计分析文档 §2.5.3 ②）。

### 4.3 `sec_option_filing`（备案表，零 schema 改动）

- `option_key` varchar(64) + `filing_key_hash` char(64) UNIQUE（含 optionKey 的 SHA-256）天然支持任意 key（详见设计分析文档 §2.5.3 ③）。
- 14 项限制纯应用层（`validateOptionKeys`），改 per-record 校验 = 纯应用层，零迁移。

### 4.4 四端拉通总表（详见设计分析文档 §2.5.4）

净 schema 迁移：**1 列**（`sec_option_scan_file_detail.platform`）。其余全为 JSON 结构 + 应用层逻辑改动。

## 5. 性能设计

| 维度                   | 评估                                                                | 结论               |
| ---------------------- | ------------------------------------------------------------------- | ------------------ |
| `optionOrder` 迭代成本 | 数组小（22 元素），迭代成本可忽略                                   | 无影响             |
| Map 值过滤             | 一行 `value instanceof Map` 判定                                    | 无影响             |
| 存量 record 兜底分支   | legacy record 走回退分支（`ALL_OPTION_KEYS`），不影响新 record 路径 | 无影响             |
| 导出动态列             | 与固定 14 列同量级（22 列 vs 14 列），Excel 列数线性增长            | 无影响             |
| 备案白名单 per-record  | 多一次 record `overview_data` JSON 解析（per 请求一次，非 per row） | 可忽略             |
| `averageRate` 过滤     | 标量自动滤掉，无额外查询                                            | 无影响             |
| 存量回归               | 318 records / 43458 file_details 抽样验证（详见设计分析文档 §2.5）  | 兜底分支保证零破坏 |

## 6. API 接口设计

### 6.1 上报接口（不变）

`POST /build-artifact/sec-option/report`（OIDC 路径 `/action-api/build-artifact/sec-option/report`）

- DTO `SecOptionScanReportDTO`：`overviewData: Map<String,Object>`、`fileDetails: List<SecOptionScanFileDetailDTO>` 通用接收，Map 吸收新字段（`optionOrder`/`name`/`description`/`scanned`/`averageRate`），`fileDetails` 元素新增 `platform`。
- 后端 pass-through 行为：插件产出字段（`name`/`description`/`platform`/`scanned`/`totalFiles`/`applicableFiles`/`yesCount`/`rate`）原样存储；filing 衍生字段（`confirmedFiles`/`confirmationCoverage`）渲染时算。

### 6.2 概览 / 文件详情 / 导出 / 备案接口（VO 改数据驱动）

| 接口     | 路径                             | VO 改动                                                                                                                          |
| -------- | -------------------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| 概览     | `POST /sec-option/overview`      | `OverviewOption` 不再固定 14 列，迭代 `overviewData.optionOrder`/Map 值；`name`/`description` 从 `options[key]` 取（缺回退常量） |
| 文件详情 | `POST /sec-option/file-detail`   | 同概览；`fileDetails[].platform` 透传；`rawOptions[key]` 缺失补 `UNSCANNED`                                                      |
| 导出     | `POST /sec-option/detail/export` | Sheet1/Sheet2 列动态（迭代 `optionOrder`/Map 值），列名取 `options[key].name`（缺回退常量）                                      |
| 备案     | `POST /sec-option/filing/*`      | 白名单 per-record 校验（按 record `optionOrder`/`keySet(Map 值)`）；`option_key` varchar(64) 不限 key                            |

后端→前端 VO 与插件→后端 payload 同构（详见设计分析文档 §2.2 后端→前端 VO 示例）。前端本次不改，VO 字段集对前端透明扩展。

## 7. 安全设计

| 维度                        | 评估                                                                                                                                          | 结论 |
| --------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- | ---- |
| 备案白名单 per-record 校验  | SQL 安全不降级：`optionKey` 仍经 server-side 校验后才进查询（参数化）；`optionOrder`/`keySet` 来自存储 blob（server-side 权威，非客户端直传） | 安全 |
| `optionOrder`/`keySet` 来源 | 存储的 `overview_data` blob（server-side 权威），插件上报后由后端存储，前端/客户端不可直传篡改                                                | 安全 |
| `averageRate` Map 值过滤    | 标量自动滤掉，防止混入 options 的标量元数据污染迭代（前向兼容矩阵详见 §2.5.5）                                                                | 安全 |
| legacy 兜底常量保留         | `SecOptionConstants` 不删，防存量 record 回归（无 `optionOrder` 时回退常量）                                                                  | 安全 |
| `platform` 列长度           | varchar(16) 限定长度，存 elf/pe/macho 三值                                                                                                    | 安全 |
| `platform` 值来源           | 插件魔数判定（MZ/`0xFEEDFACE` 等），后端 pass-through 存储，非客户端可篡改                                                                    | 安全 |
| DTO Map 通用接收            | `overviewData: Map<String,Object>` 通用接收任意 key，无注入风险（JSON 反序列化，非字符串拼接 SQL）                                            | 安全 |
| 备案写操作鉴权              | 不变（复用既有 `security_compilation_options_filing_approver` 角色码 + 项目成员横向校验，详见 `sec-option-scan-optimization` design.md）      | 安全 |

> 本改动属后端契约重构（pass-through），不涉及鉴权通道变化、默认值变化、失败语义变化；`scanned` 字段归属迁移（后端推断 → 插件显式声明）属展示元数据源迁移，不影响对外行为契约（前端 `scanned!==false` 过滤逻辑兼容，absent 与 `scanned:false` 等价）。
