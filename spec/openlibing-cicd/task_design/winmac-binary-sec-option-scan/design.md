# Design: 安全编译选项插件支持windows和macos的二进制扫描（后端 v4）

> FE 需求名称：安全编译选项插件支持windows和macos的二进制扫描
> 业务 Issue（跨仓）：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> 仓库：openlibing-cicd（后端开发，Full 模式）
> change-name：winmac-binary-sec-option-scan
> spec 版本：v4（驳回复用 key，各平台独立 key）
> 权威设计源：`sec-option-windows-macos-analysis.md` §2.6（v4 目录）、§2.2（协议自描述）、§2.5（DB 拉通）、§2.5.5（averageRate 兼容）

---

## 1. 方案设计

### 1.1 总体方案：后端 pass-through 重构

后端从「编译期常量驱动」转为「数据驱动」——剔除对 `SecOptionConstants.ALL_OPTION_KEYS`（14 项固定 ELF key）的迭代依赖，改为从存储的 `overviewData` blob 中读取 `optionOrder`（数组，插件给展示序）或 `options.keySet()`（过滤 Map 值，滤掉标量 `averageRate`）决定渲染/导出/白名单的 key 集与顺序。**插件是「有哪些 key、每个 key 怎么展示」的唯一真源**，后端只做 storage + auth + filing + forward。

### 1.2 v4 key 集说明（30 key，无复用）

依据计划文档 §2.6（权威目录，取代 §2.3 复用目录）：

- **ELF 14（platform="elf"，原生 key，不变）**：`bindNow nx pic pie relro sp rpath fortify ftrapv strip aslr fvisibility fstackCheck stackClash`
- **PE 8（platform="pe"，PE 原生 key，不复用 ELF）**：`dep dynamicBase highEntropyASLR cfg safeSEH gs authenticode peStrip`
- **Mach-O 8（platform="macho"，Mach-O 原生 key，不复用 ELF）**：`mhPie stackCanary machoFortify machoStrip hardenedRuntime libraryValidation restrict notarization`

30 key 全部 distinct，无跨平台 key 共享（v3 复用项的 PE/Mach-O 原生名已对齐：DEP→`dep` 非 `nx`、DYNAMICBASE→`dynamicBase` 非 `pie`、/GS→`gs` 非 `sp`、调试剥离→`peStrip` 非 `strip`；MH_PIE→`mhPie`、栈金丝雀→`stackCanary`、_FORTIFY_SOURCE→`machoFortify`、符号剥离→`machoStrip`）。`optionOrder` 数组为 30 key 序（ELF 14 → PE 8 → Mach-O 8）。

### 1.3 后端逻辑不依赖 key 集合（核心）

**v4 对后端 pass-through 重构逻辑零额外改动**。后端数据驱动迭代 `optionOrder`（30 key 序）或 `options.keySet()` 过滤 Map 值，容忍任意 key 集——v4 只是 key 集从 v3 的 22 变 30、无跨平台复用；后端迭代逻辑同一套，无需区分 ELF/PE/Mach-O 平台。每 key 仅聚合本平台文件（如 `nx` 只聚合 ELF 文件、`dep` 只聚合 PE 文件、`mhPie` 只聚合 Mach-O 文件），聚合行为由插件产出，后端不解释。

### 1.4 与协议的关系（§2.2）

后端→前端 VO 与插件→后端 payload **同构**（自描述、同构）：`overviewData.options[key]` 内联 `name`/`description`/`scanned`/`totalFiles`/`applicableFiles`/`yesCount`/`rate`（`platform` 不在此层——聚合层跨文件，混合 record 时歧义；`platform` 只在 `fileDetails[].platform` per-file 单一）。filing 衍生字段（`confirmedFiles`/`confirmationCoverage`）由后端渲染时从 `sec_option_filing` 表 + 存储的 `applicableFiles` 计算并 append 到 VO（非 pass-through，与今天一致）。前端本次不改、协议先行。

### 1.5 与 v3/v4 的差异矩阵

| 维度                             | v3（复用）                             | v4（独立 key）                             | 后端逻辑变化                |
| -------------------------------- | -------------------------------------- | ------------------------------------------ | --------------------------- |
| key 总数                         | 22（5 复用）                           | **30**（无复用）                           | key 集扩大，迭代逻辑不变    |
| `overviewData.options[key]` 聚合 | 复用 key 跨平台聚合                    | **每 key 仅聚合本平台文件**                | 无跨平台聚合，后端不感知    |
| `optionOrder`                    | 22 key 序                              | **30 key 序**                              | 序列变长，迭代逻辑不变      |
| `fileDetails[].options`          | 本平台 key 子集（复用 key 多平台出现） | 本平台 key 子集（**每 key 仅一平台产出**） | 后端补 `UNSCANNED` 逻辑不变 |
| 后端 pass-through                | 迭代 optionOrder/Map 值                | **迭代 optionOrder/Map 值**（零额外改动）  | —                           |
| 后端 schema                      | file_detail ADD platform               | **不变**（净 1 列）                        | —                           |
| legacy 兜底                      | ALL_OPTION_KEYS 14（ELF）              | **不变**（存量 record 仍 14 ELF key）      | —                           |
| averageRate 兼容                 | 留 options + Map 值过滤                | **不变**                                   | —                           |

---

## 2. 实现逻辑设计

### 2.1 改造点总览（7 处，对照计划文档 §2.2 + §3.2 证据）

| #   | 方法 / 文件:行                                              | 现状（剔除）                                                                          | 改造（数据驱动）                                                                                                                                 |
| --- | ----------------------------------------------------------- | ------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| 1   | `buildOverviewOptions` `SecOptionScanServiceImpl.java:1064` | `for (String key : SecOptionConstants.ALL_OPTION_KEYS)`                               | 迭代 `optionOrder`（有则）或 `options.keySet()` 过滤 Map 值（无 optionOrder 时）                                                                 |
| 2   | `buildFileSecOptionItem` `:1182`                            | `for (String key : SecOptionConstants.ALL_OPTION_KEYS)` 缺失补 `UNSCANNED`            | 按 record 的 `optionOrder`/`options.keySet()` 过滤 Map 值迭代列；缺失 key 补 `UNSCANNED`；`platform` pass-through 进 VO                          |
| 3   | Excel 导出 Sheet1/Sheet2 `:2336, :2380`                     | `for (String key : SecOptionConstants.ALL_OPTION_KEYS)` 列名取 `OPTION_DISPLAY_NAMES` | 动态列：按 record `optionOrder`/keyset 生成列；列名取 `overviewData.options[key].name`，缺失回退 `OPTION_DISPLAY_NAMES`                          |
| 4   | `extractScanOptionsFromOverviewData` `:1341`（含 `:1354`）  | `ALL_OPTION_KEYS ∩ options` 过滤 `averageRate`                                        | 迭代 `optionOrder`（有则）或 `options.keySet()` 过滤 Map 值，自动滤掉 `averageRate` 等标量                                                       |
| 5   | `enrichOverviewData` `:1961-1989`（含 `:1968`）             | 对固定 14 注入 `scanned:false`                                                        | **删除注入逻辑**（`scanned` 由插件显式声明，§2.2 A 方案）；保留 `options` 子对象提升到 flat + `rate` 字符串化（`-1` → `N/A`），按实际 key 集处理 |
| 5'  | `computeFilingCoverage` `:2021-2026`（含 `:2026`）          | `for (String key : SecOptionConstants.ALL_OPTION_KEYS)` 累加 `applicableFiles`        | 按 flat overview 的实际 key 集（过滤 Map 值）累加 `applicableFiles`                                                                              |
| 6   | `validateOptionKeys` `:1802-1812`                           | `!ALL_OPTION_KEYS.contains(key)` → 拒绝                                               | 按 record 的 `optionOrder`/`options.keySet()` 过滤 Map 值生成的 `Set<String>` 校验（per-record、server-side 权威）                               |
| 7   | `SecOptionConstants.java`（legacy 兜底）                    | 14 ELF key + `OPTION_DISPLAY_NAMES` + `OPTION_DESCRIPTIONS`                           | **保留作 legacy 兜底，不删**——历史 record（无 `optionOrder`/`name`/`description`）回退此常量决定顺序与展示名                                     |

### 2.2 关键迭代模式（统一）

所有数据驱动迭代点统一用以下模式（伪代码）：

```java
// 1. 从存储 blob 解析出 optionOrder 与 options Map
Map<String, Object> overview = parseOverviewData(record.getOverviewData());
Map<String, Object> optionsMap = (Map<String, Object>) overview.getOrDefault("options", emptyMap());
List<String> optionOrder = (List<String>) overview.get("optionOrder");  // 可能 null（legacy）

// 2. 决定迭代 key 集 + 顺序
List<String> keys;
if (optionOrder != null && !optionOrder.isEmpty()) {
    keys = optionOrder;  // 新 record：按插件给的展示序
} else {
    // legacy record（无 optionOrder）或新 record 无 optionOrder：回退 keySet 过滤 Map 值
    keys = new ArrayList<>();
    for (Map.Entry<String, Object> e : optionsMap.entrySet()) {
        if (e.getValue() instanceof Map) {  // 过滤 averageRate 等标量（§2.5.5）
            keys.add(e.getKey());
        }
    }
    // legacy 兜底：若 keySet 为空（极端 corrupt），回退 ALL_OPTION_KEYS 顺序
    if (keys.isEmpty()) {
        keys = SecOptionConstants.ALL_OPTION_KEYS;
    } else if (optionOrder == null) {
        // legacy record：按 ALL_OPTION_KEYS 顺序排序（保持历史展示序）
        keys.sort(Comparator.comparingInt(k -> SecOptionConstants.ALL_OPTION_KEYS.indexOf(k)));
    }
}

// 3. 迭代 keys 渲染/导出/白名单
for (String key : keys) {
    Map<String, Object> det = (Map<String, Object>) optionsMap.getOrDefault(key, emptyMap());
    // pass-through: name/description/scanned/totalFiles/applicableFiles/yesCount/rate
    // filing 衍生: confirmedFiles/confirmationCoverage 从 filingStats 算
    String name = (String) det.getOrDefault("name",
        SecOptionConstants.OPTION_DISPLAY_NAMES.getOrDefault(key, key));  // legacy 兜底
    String description = (String) det.getOrDefault("description",
        SecOptionConstants.OPTION_DESCRIPTIONS.getOrDefault(key, ""));  // legacy 兜底
    boolean scanned = !Boolean.FALSE.equals(det.get("scanned")) && !det.isEmpty();
    // ...
}
```

### 2.3 per-record 白名单（validateOptionKeys 改造）

`validateOptionKeys` 改为按 record 上下文校验。三调用点：

- **`saveFiling:1422`**：filing item 携带 `recordId`（雪花 ID，雪花 ID 以字符串透传避免失真）→ 反查 `sec_option_scan_record` 取 `overview_data` → 解析 `optionOrder`/`options.keySet()` 过滤 Map 值生成 `Set<String> allowedKeys` → 校验每个 `optionKey ∈ allowedKeys`。
- **`listFiling:1625` / `listFilers:1832`**：query 携带 `projectId`/`recordId`（或 `gitUrl`/`packageName`/`packagePath` 隔离维度）→ 反查 record（s） → 取 `optionOrder`/keyset union 作为白名单；若 query 跨多 record，取 union（任一 record 含该 key 即放行）。

**SQL 安全不降级**：白名单仍是 server-side 集合判定（`allowedKeys.contains(key)`），`optionKey` 作为参数化查询入参前已通过白名单校验，杜绝任意 key 透传引发 SQL 行展开/聚合异常。

### 2.4 averageRate 前向兼容（§2.5.5 核心机制）

`averageRate` 留在 `overviewData.options` 内（与 ELF 脚本字节不变一致，ELF 脚本不改继续放 `options`）。后端迭代时通过「Map 值过滤」自动滤掉标量 `averageRate`——`optionsMap.entrySet()` 中 `value instanceof Map` 才作为 option 项，标量（`averageRate` number 等）自动滤掉。一行判定，兼容任意未来混入 options 的标量元数据。

四象限兼容矩阵（详见计划文档 §2.5.5）：

| 场景                   | averageRate 位置     | 迭代行为                                                                  | 结果                |
| ---------------------- | -------------------- | ------------------------------------------------------------------------- | ------------------- |
| legacy record + 新后端 | options 内（number） | optionOrder 缺失 → 回退 `options.keySet()` 过滤 Map 值 → averageRate 滤掉 | ✓                   |
| 新 record + 新后端     | options 内（number） | 迭代 optionOrder（不含 averageRate）                                      | ✓                   |
| 新 record + 旧后端     | options 内（number） | 旧 `ALL_OPTION_KEYS ∩ options` → averageRate 不在 14 内 → 滤掉            | ✓（旧逻辑本就容忍） |
| legacy record + 旧后端 | options 内（number） | 同上                                                                      | ✓（现状）           |

---

## 3. 类设计

### 3.1 DTO（入参，插件→后端 payload）

| 类                       | 改动                                                                                                                                                                                                       |
| ------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SecOptionScanReportDTO` | fileDetail 子结构（`SecOptionFileDetailDTO` 内嵌或同级）加 `platform` 字段（String，elf/pe/macho）；`overviewData` Map<String,Object> 不变（json 吸收新字段 `name`/`description`/`scanned`/`optionOrder`） |

### 3.2 Entity（DB 表映射）

| 类                              | 改动                                                                                             |
| ------------------------------- | ------------------------------------------------------------------------------------------------ |
| `SecOptionScanFileDetailEntity` | 加 `@TableField("platform") private String platform;`（对应 DB 新增 `platform varchar(16)` 列）  |
| `SecOptionScanRecordEntity`     | **无改动**——`overview_data` json 列吸收 `optionOrder`/`name`/`description`/`scanned`，零字段变化 |
| `SecOptionFilingEntity`         | **无改动**——`option_key` varchar(64) + `filing_key_hash` 天然支持任意 key                        |

### 3.3 VO（出参，后端→前端）

| 类                                                        | 改动                                                                                                                                                                          |
| --------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SecOptionOverviewVO.OverviewOption`                      | 加 `name`、`description` 字段（pass-through 自 `overviewData.options[key]`）；`key/scanned/totalFiles/applicableFiles/yesCount/rate/confirmedFiles/confirmationCoverage` 保留 |
| `SecOptionFileDetailVO.FileSecOptionItem`                 | 加 `platform` 字段（pass-through 自 `fileDetail.platform`）；`filePath/fileName/rawOptions/options` 保留                                                                      |
| `SecOptionOptionExcelRow` / `SecOptionFileResultExcelRow` | 列定义改为动态（按 record `optionOrder`/keyset 生成列名与列数）；`name` 取 `overviewData.options[key].name`，缺失回退 `OPTION_DISPLAY_NAMES`                                  |

### 3.4 Service（核心改造）

| 类 / 方法                                                                       | 改动                                                                                                                                    |
| ------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| `SecOptionScanServiceImpl#reportScan`                                           | 存储时把 `fileDetail.platform` 写入 entity `platform` 字段（MyBatis-Plus `@TableField` 自动映射）                                       |
| `SecOptionScanServiceImpl#buildOverviewOptions:1061`                            | 迭代 `optionOrder`/keySet 过滤 Map 值；`name/description/scanned` pass-through；`confirmedFiles/confirmationCoverage` 渲染时算          |
| `SecOptionScanServiceImpl#buildFileSecOptionItem:1173`                          | 按 record `optionOrder`/keySet 过滤 Map 值迭代列；缺失补 `UNSCANNED`；`platform` pass-through                                           |
| `SecOptionScanServiceImpl#enrichOverviewData:1961`                              | **删除**对固定 14 注入 `scanned:false` 逻辑；保留 `options` 子对象提升到 flat + `rate` 字符串化（`-1` → `N/A`），按实际 key 集处理      |
| `SecOptionScanServiceImpl#computeFilingCoverage:2021`                           | 按 flat overview 实际 key 集（过滤 Map 值）累加 `applicableFiles`                                                                       |
| `SecOptionScanServiceImpl#extractScanOptionsFromOverviewData:1341`              | 迭代 `optionOrder`/keySet 过滤 Map 值；自动滤掉 `averageRate` 等标量                                                                    |
| `SecOptionScanServiceImpl#validateOptionKeys:1802`                              | 改签名接收 `recordId`（或 record entity / overviewData），按 record `optionOrder`/keySet 过滤 Map 值生成 `Set<String> allowedKeys` 校验 |
| `SecOptionScanServiceImpl#saveFiling:1376` / `#listFiling` / `#listFilers:1818` | 调用 `validateOptionKeys` 时传入 record 上下文（反查 record 取 overview_data）                                                          |

### 3.5 Constants（legacy 兜底，保留）

| 类                   | 改动                                                                                                                                                                                                                                                                                             |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `SecOptionConstants` | **无改动，保留作 legacy 兜底**——`ALL_OPTION_KEYS`（14 ELF key）+ `OPTION_DISPLAY_NAMES` + `OPTION_DESCRIPTIONS` + `UNSCANNED_VALUE`/`N_A_VALUE`/`FILING_VALUE_YES`/`FILING_STATUS_*`/`SCAN_VALUE_*` 常量全部保留；历史 record（无 `optionOrder`/`name`/`description`）回退此常量决定顺序与展示名 |

### 3.6 新增辅助方法（私有，SecOptionScanServiceImpl 内）

```java
// 从 overviewData 解析出有序 key 集（optionOrder 优先，无则 keySet 过滤 Map 值，再无则 ALL_OPTION_KEYS 兜底）
private List<String> resolveOptionKeys(Map<String, Object> overview);

// 从 overviewData 解析出 key→optionDetail Map（过滤 averageRate 等标量）
private Map<String, Map<String, Object>> resolveOptionDetails(Map<String, Object> overview);

// 按 recordId 反查 record 取 overview_data，生成 per-record 白名单 Set<String>
private Set<String> resolveAllowedKeys(Long recordId);
```

---

## 4. 数据模型设计

### 4.1 `sec_option_scan_record`（概览记录，零迁移）

| 列                                                                                                                                                       | 类型             | 改动                                                                                                                                                                                                              |
| -------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `id`                                                                                                                                                     | bigint PK        | —                                                                                                                                                                                                                 |
| `git_url` / `pipeline_run_id` / `run_number` / `package_name` / `package_path` / `pipeline_name`                                                         | varchar          | —                                                                                                                                                                                                                 |
| `overview_data`                                                                                                                                          | **MySQL `json`** | **零 schema 改动**——json 列自动吸收新增字段：`optionOrder: [key...]`（30 key 序）、`options[key]` 内联 `name/description/scanned`（per option）、保留 `averageRate`（在 options 内）+ `failedCount`/`failedFiles` |
| `detection_started_at` / `detection_completed_at` / `status` / `error_message` / `artifact_download_url` / `package_download_accessible` / `create_time` | —                | —                                                                                                                                                                                                                 |

**存量数据**：318 records，`overview_data.options[key]` 只有 `{yesCount, applicableFiles, rate}`（无 `name`/`description`/`scanned`/`optionOrder`）——后端渲染时回退 `SecOptionConstants` 兜底，零回归。

### 4.2 `sec_option_scan_file_detail`（文件明细，**ADD 1 列**）

| 列                                                                          | 类型                         | 改动                                                                                                                          |
| --------------------------------------------------------------------------- | ---------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `id` / `record_id` / `git_url` / `package_name` / `file_path` / `file_name` | —                            | —                                                                                                                             |
| **`platform`**                                                              | **varchar(16) DEFAULT NULL** | **✅ 新增**（`ADD COLUMN platform varchar(16) DEFAULT NULL COMMENT '文件平台 elf/pe/macho（插件魔数判定）' AFTER file_name`） |
| `options` / `raw_options`                                                   | json                         | **不变**（仍纯 key→value；platform 不塞进 raw_options，避免污染数据驱动迭代）                                                 |
| `created_at`                                                                | datetime                     | —                                                                                                                             |

**存量数据**：43458 file_details，`platform` 为 NULL——后端渲染时 `platform` 缺失视为 `null`/不展示（legacy record 无 platform 字段，与今天一致）。

### 4.3 `sec_option_filing`（备案，零迁移）

| 列                | 类型            | 改动                                             |
| ----------------- | --------------- | ------------------------------------------------ |
| `option_key`      | varchar(64)     | **不变**（DB 层不限 key 集合，天然支持任意 key） |
| `filing_key_hash` | char(64) UNIQUE | **不变**（含 optionKey 的 SHA-256）              |
| 其余              | —               | —                                                |

14 项限制纯应用层（`validateOptionKeys`），白名单改 per-record 即可，零迁移。

### 4.4 净 schema 迁移

**1 列**：`sec_option_scan_file_detail.platform`。其余全为 JSON 结构变化（`overview_data` json 吸收）+ 应用层逻辑改动。

---

## 5. 性能设计

### 5.1 迭代复杂度

- `resolveOptionKeys`：O(n)，n = record 实际 key 数（legacy 14，新 record ≤30）。
- per-record 白名单 `Set<String>.contains`：O(1)。
- Map 值过滤 `instanceof Map`：单次判定，无额外开销。

### 5.2 内存压力

- `resolveOptionDetails` 复用已解析的 `overviewData` Map，不重复反序列化。
- per-record 白名单 `Set<String>` 仅在 `validateOptionKeys` 调用时构造，调用结束即释放。

### 5.3 DB 查询增量

- `saveFiling` 原本就 `selectById(recordId)` 反查 record（line 1390），per-record 白名单复用此查询，**零额外 DB 查询**。
- `listFiling` / `listFilers` 原本按 projectId 查询，per-record 白名单按 projectId 反查 record 集合（一次 `SELECT overview_data FROM sec_option_scan_record WHERE project_id = ?`）——增量 1 次查询，可接受；若 record 量大可加缓存（本次不优化，存量 318 records 量级无压力）。

### 5.4 Excel 导出

动态列数 = record 实际 key 数（legacy 14，新 record ≤30）；Apache POI 写列开销 O(cols × rows)，存量 43458 file_details × 14 列 ≈ 60 万单元格，与今天一致；新 record 30 列 × 文件数 ≈ 2 倍单元格，POI 可承受（SXSSF 流式写）。

---

## 6. API 接口设计

### 6.1 POST `/sec-option/report`（OIDC 路径 `/action-api/build-artifact/sec-option/report`）

**入参**（`SecOptionScanReportDTO`）：

- 既有字段不变（`gitUrl`/`pipelineRunId`/`runNumber`/`packageName`/`packagePath`/`pipelineName`/`status`/`errorMessage`/`detectionStartedAt`/`detectionCompletedAt`/`artifactDownloadUrl`）。
- `overviewData`（Map<String,Object>）吸收新字段：`optionOrder: [key...]`（30 key 序）、`options[key]` 内联 `name`/`description`/`scanned`/`totalFiles`/`applicableFiles`/`yesCount`/`rate`、保留 `averageRate`（在 options 内）+ `failedCount`/`failedFiles`。
- `fileDetails[]` 每项加 `platform`（elf/pe/macho，per-file 单一）。

**行为**：后端 pass-through——`overviewData` 整体 JSON 化写入 `sec_option_scan_record.overview_data`（json 列吸收）；`fileDetails[].platform` 写入 `sec_option_scan_file_detail.platform`。

**本次接口签名级无变动**（`overviewData` 已是 `Map<String,Object>`、`options` 已是 `Map<String,String>`）——DTO 类零签名变化，仅 fileDetail 子结构加 `platform` 字段。

### 6.2 GET `/sec-option/overview`（概览查询）

**出参**（`SecOptionOverviewVO`）：

- `overviewData.options[]`（List<OverviewOption>）每项加 `name`/`description`（pass-through 自存储 blob）；`key`/`scanned`/`totalFiles`/`applicableFiles`/`yesCount`/`rate`/`confirmedFiles`/`confirmationCoverage` 保留。
- 列数动态：legacy record 14 项，新 record 按 `optionOrder`（≤30 key）。

### 6.3 GET `/sec-option/file-detail`（文件详情）

**出参**（`SecOptionFileDetailVO`）：

- `fileDetails[]` 每项加 `platform`（pass-through）；`filePath`/`fileName`/`rawOptions`/`options` 保留。
- 列名/描述从概览 `overviewData.options[key].name/description` 取（前端按此迭代）。

### 6.4 GET `/sec-option/export`（Excel 导出）

**行为**：Sheet1/Sheet2 列按 record `optionOrder`/keyset 动态生成；列名取 `overviewData.options[key].name`，缺失回退 `OPTION_DISPLAY_NAMES`。

### 6.5 POST `/sec-option/filing/save`（备案保存）

**入参**（`SecOptionFilingDTO`）：携带 `recordId` + filing items（`optionKey`/`filingValue`）。

**白名单**：`validateOptionKeys` 按 record 的 `optionOrder`/`options.keySet()` 过滤 Map 值生成 `allowedKeys` 校验每个 `optionKey`；server-side 权威、SQL 安全不降级。

### 6.6 GET `/sec-option/filing/list` / `/sec-option/filers`（备案列表 / 备案人名单）

**白名单**：query 携带 `projectId`/`recordId` → 反查 record（s）→ `optionOrder`/keyset union 作为白名单校验 `query.getOptionKeys()`。

### 6.7 接口变动检测结论

**无 HTTP 接口路径变化、无 Mapping 注解方法增删**。仅有：

- DTO 子结构加字段（`platform`）——签名级兼容（Map<String,Object> 吸收）。
- VO 加字段（`name`/`description`/`platform`）——前端可忽略新字段，向后兼容。

按 `generate-frontend-api-doc` skill 判定细则，**本次无前端需要对应适配的接口变动**（前端本次不改，协议先行；前端后续按 `optionOrder` 迭代即可）。自检结论记录「无接口变更（仅 VO/DTO 字段扩展，向后兼容）」。

---

## 7. 安全设计

### 7.1 per-record 白名单 SQL 安全（核心）

`validateOptionKeys` 改 per-record 后，**SQL 安全不降级**：

- 白名单仍是 server-side 集合判定（`allowedKeys.contains(key)`），`optionKey` 作为参数化查询入参前已通过白名单校验。
- `allowedKeys` 来源于 record 的 `overview_data`（server-side 权威，非前端传入），前端无法注入任意 key。
- 杜绝任意 `optionKey` 透传引发 SQL 行展开/聚合异常（如 `optionKey = "'; DROP TABLE--"`）。

### 7.2 `optionOrder`/keySet server-side 权威

`optionOrder`（30 key 序）与 `options.keySet()` 均来自后端存储的 `overview_data` blob（插件上报 → 后端存储 → 后端渲染时读），**前端无法篡改**。前端迭代 VO 时只能按后端给的 key 集，无法注入新 key。

### 7.3 averageRate Map 值过滤不参与 SQL

`averageRate` 留在 `options` 内，但后端迭代时通过 `value instanceof Map` 过滤掉，**不参与 SQL 查询、不参与白名单**——杜绝标量混入迭代引发类型转换异常或 SQL 参数化失败。

### 7.4 `platform` 字段只读校验

`fileDetails[].platform` 由插件魔数判定产出（elf/pe/macho），后端 pass-through 存储与渲染，**不做业务校验**（不限制取值范围——若插件产出未知平台值，后端原样存储，前端展示原值）。若未来需校验，加 `Set<String> ALLOWED_PLATFORMS = Set.of("elf","pe","macho")` 判定，但本次不引入（保持 pass-through 语义）。

### 7.5 历史数据零回归

存量 318 records / 43458 file_details（无 `optionOrder`/`name`/`description`/`platform`）通过 legacy 兜底（`SecOptionConstants.ALL_OPTION_KEYS` 顺序 + `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS` 展示名 + `platform=null` 不展示）保证渲染与今天一致——**零存量回归**。

### 7.6 备案白名单不降级

per-record 白名单相比全局 14 白名单：

- **安全性不降级**：仍是 server-side 集合判定，前端无法注入。
- **覆盖面扩大**：legacy record 仍 14 key，新 record 30 key——白名单随 record 实际 key 集动态扩大，但不引入新攻击面（key 仍来自 server-side overview_data）。

### 7.7 引用

- 协议自描述：计划文档 §2.2。
- DB 拉通（BETA 实测）：§2.5。
- averageRate 兼容：§2.5.5。
- v4 目录（权威，取代 §2.3）：§2.6。

---

## 附录 A：v4 完整 key 目录（30 key，无复用）

| 平台  | key               | name              | description            | 底层                                     |
| ----- | ----------------- | ----------------- | ---------------------- | ---------------------------------------- |
| elf   | bindNow           | BIND_NOW          | 立即绑定               | DT_BIND_NOW / DF_BIND_NOW                |
| elf   | nx                | NX                | 堆栈不可执行           | PT_GNU_STACK 非 PF_X                     |
| elf   | pic               | PIC               | 地址无关               | -fPIC                                    |
| elf   | pie               | PIE               | 随机化                 | ET_DYN / DF_1_PIE                        |
| elf   | relro             | RELRO             | GOT表部分定向只读      | PT_GNU_RELRO                             |
| elf   | sp                | SP                | 栈保护                 | __stack_chk_fail                         |
| elf   | rpath             | NO Rpath          | 动态库搜索路径（禁选） | DT_RPATH/DT_RUNPATH                      |
| elf   | fortify           | FS                | 缓冲区溢出保护         | _FORTIFY_SOURCE                          |
| elf   | ftrapv            | Ftrapv            | 整数溢出陷阱           | -ftrapv                                  |
| elf   | strip             | Strip             | 删除符号表             | .symtab/.strtab 缺失                     |
| elf   | aslr              | ASLR              | 地址空间随机化         | 依赖 PIE                                 |
| elf   | fvisibility       | Fvisibility       | 符号可见性隐藏         | -fvisibility=hidden                      |
| elf   | fstackCheck       | Fstackcheck       | 栈检查                 | -fstack-check                            |
| elf   | stackClash        | Fstackclash       | 栈冲突保护             | -fstack-clash-protection                 |
| pe    | dep               | DEP               | 数据执行保护           | IMAGE_DLLCHARACTERISTICS_NX_COMPAT       |
| pe    | dynamicBase       | DynamicBase       | 动态基址（ASLR）       | IMAGE_DLLCHARACTERISTICS_DYNAMIC_BASE    |
| pe    | highEntropyASLR   | HighEntropyASLR   | 高熵地址空间随机化     | IMAGE_DLLCHARACTERISTICS_HIGH_ENTROPY_VA |
| pe    | cfg               | CFG               | 控制流防护             | IMAGE_DLLCHARACTERISTICS_GUARD_CF        |
| pe    | safeSEH           | SafeSEH           | 安全异常处理           | Load Config SEHandlerTable/Count         |
| pe    | gs                | GS                | 栈 Cookie（/GS）       | __security_cookie 符号                   |
| pe    | authenticode      | Authenticode      | 数字签名               | WIN_CERTIFICATE                          |
| pe    | peStrip           | PE Strip          | 调试信息剥离           | 无 IMAGE_DEBUG_DIRECTORY                 |
| macho | mhPie             | MH PIE            | 位置无关可执行         | MH_PIE flag                              |
| macho | stackCanary       | Stack Canary      | 栈金丝雀               | __stack_chk_fail/__stack_chk_guard       |
| macho | machoFortify      | Fortify           | 缓冲区溢出保护         | _FORTIFY_SOURCE（_chk 函数）             |
| macho | machoStrip        | Strip             | 符号表剥离             | LC_SYMTAB nlist 剥离                     |
| macho | hardenedRuntime   | HardenedRuntime   | 硬化运行时             | LC_CODE_SIGNATURE CS_RUNTIME             |
| macho | libraryValidation | LibraryValidation | 库验证                 | CS_LIBRARY_VALIDATION                    |
| macho | restrict          | Restrict          | 限制段                 | __RESTRICT segment                       |
| macho | notarization      | Notarization      | 公证                   | 公证票据                                 |

> 30 key 全部 distinct，每 key 仅属一平台。`optionOrder` 数组为 ELF 14 → PE 8 → Mach-O 8 顺序。
