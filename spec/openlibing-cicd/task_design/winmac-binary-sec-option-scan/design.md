# Design: winmac-binary-sec-option-scan（openlibing-cicd 后端 v6 终稿）

> 仓库：`openlibing-cicd`（后端，Full 模式）
> FE 需求名称：`安全编译选项插件支持windows和macos的二进制扫描`
> 跨仓 Issue：https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> change-name：`winmac-binary-sec-option-scan`
> 版本：v6 终稿（累积 v3 架构 + v4 互斥 key + v5 行业 name + option.platform + v6 去 notarization + N/A 补齐 + 导出平台属性/标红）
> 本设计文档自包含（§1-8 为完整设计依据），演进决策记录见 proposal.md §5。

---

## 1. 方案设计

### 1.1 总体方案：pass-through（剔除固定 14 项迭代）+ v6 增量

后端 `SecOptionScanServiceImpl` 当前在 6 处渲染/导出 + 1 处备案白名单硬编码迭代 `SecOptionConstants.ALL_OPTION_KEYS`（固定 14 ELF key），新 key 无法进入概览/文件详情/导出/备案。本设计按 v3 决策**剔除固定 14 项处理逻辑、改为 pass-through 数据驱动**，并叠加 v6 增量（透传 platform、不补 UNSCANNED、导出平台属性 + NO 标红）。

**核心原则（§2.2）**：后端不解释 key 集合，只做 storage + auth + filing + forward。插件是「有哪些 key、每个 key 怎么展示」的唯一真源。后端对插件产出字段（`name`/`description`/`platform`/`scanned`/`totalFiles`/`applicableFiles`/`yesCount`/`rate`）做 pass-through；对 filing 衍生字段（`confirmedFiles`/`confirmationCoverage`）仍由后端渲染时计算并 append 到 VO（filing 数据只在后端侧，不进存储 blob）。

### 1.2 v6 终稿要点（后端视角）

| 维度                             | v5                                      | v6                                                   | 变化                                 |
| -------------------------------- | --------------------------------------- | ---------------------------------------------------- | ------------------------------------ |
| key 总数                         | 30（ELF 14 + PE 8 + Mach-O 8）          | **29**（去 notarization，Mach-O 8→7）                | optionOrder 29 key                   |
| `overviewData.options[key]` 字段 | 8（含 platform）                        | **8（不变）**                                        | —                                    |
| `fileDetails[].options` 语义     | absent（后端补 UNSCANNED）              | **全 29 key 补齐 N/A**（插件补，后端不补 UNSCANNED） | 后端渲染不再补 UNSCANNED             |
| 导出 Sheet1                      | 14 选项行                               | **+ 选项 platform 列**（29 行）                      | 加 platform 列                       |
| 导出 Sheet2                      | 14 选项列固定                           | **+ 文件 platform 列 + 29 列平铺 + NO 标红**         | 加 platform 列 + 动态 29 列 + 红字体 |
| 后端 pass-through                | 迭代 optionOrder/Map 值 + 透传 platform | **不变**（多透传 platform 已在 v5）                  | 零逻辑改动                           |
| 后端 schema                      | file_detail ADD platform                | **不变**（净 1 列）                                  | —                                    |
| averageRate 兼容                 | 留 options + Map 值过滤                 | **不变**                                             | —                                    |
| legacy 兜底                      | SecOptionConstants 14 ELF key           | **不变**（旧 name 回退）                             | —                                    |

### 1.3 29 key 目录（v6 终稿，全 distinct）

`optionOrder` = ELF 14 → PE 8 → Mach-O 7（共 29）：

| 平台     | key 数                   | keys                                                                                           |
| -------- | ------------------------ | ---------------------------------------------------------------------------------------------- |
| ELF      | 14                       | bindNow/nx/pic/pie/relro/sp/rpath/fortify/ftrapv/strip/aslr/fvisibility/fstackCheck/stackClash |
| PE       | 8                        | dep/dynamicBase/highEntropyASLR/cfg/safeSEH/gs/authenticode/peStrip                            |
| Mach-O   | **7**（去 notarization） | mhPie/stackCanary/machoFortify/machoStrip/hardenedRuntime/libraryValidation/restrict           |
| **合计** | **29**                   | —                                                                                              |

`overviewData.options[key]` = 8 字段：`{name, description, platform, scanned, totalFiles, applicableFiles, yesCount, rate}`（v5 的 8 字段，v6 不变）。`name` 取行业标准命名（SSP/RPATH/DEP/ASLR/PIE/STRIP/FORTIFY 等，可跨平台同名）；`platform` 由插件按产出该 key 的检测器平台填入（elf/pe/macho），是 key 的静态属性（v4 互斥保证每 key 仅一平台）。

### 1.4 协议契约（§2.2，两端同构）

**插件 → 后端 payload**（`overviewData.options[key]` 自描述 8 字段 + `fileDetails[].platform` per-file + `fileDetails[].options` 全 29 key 补齐 N/A）：

```jsonc
{
  "overviewData": {
    "totalScannedFiles": 3,
    "failedCount": 0,
    "failedFiles": [],
    "optionOrder": [
      "bindNow",
      "nx",
      "pic",
      "pie",
      "relro",
      "sp",
      "rpath",
      "fortify",
      "ftrapv",
      "strip",
      "aslr",
      "fvisibility",
      "fstackCheck",
      "stackClash",
      "dep",
      "dynamicBase",
      "highEntropyASLR",
      "cfg",
      "safeSEH",
      "gs",
      "authenticode",
      "peStrip",
      "mhPie",
      "stackCanary",
      "machoFortify",
      "machoStrip",
      "hardenedRuntime",
      "libraryValidation",
      "restrict",
    ],
    "options": {
      "nx": {
        "name": "NX",
        "description": "堆栈不可执行",
        "platform": "elf",
        "scanned": true,
        "totalFiles": 1,
        "applicableFiles": 1,
        "yesCount": 1,
        "rate": 100.0,
      },
      "dep": {
        "name": "DEP",
        "description": "数据执行保护",
        "platform": "pe",
        "scanned": true,
        "totalFiles": 1,
        "applicableFiles": 1,
        "yesCount": 1,
        "rate": 100.0,
      },
      "mhPie": {
        "name": "PIE",
        "description": "随机化",
        "platform": "macho",
        "scanned": true,
        "totalFiles": 1,
        "applicableFiles": 1,
        "yesCount": 1,
        "rate": 100.0,
      },
      "averageRate": 88.89,
    },
  },
  "fileDetails": [
    {
      "filePath": "bin/app.elf",
      "fileName": "app.elf",
      "platform": "elf",
      "options": {
        "bindNow": "YES",
        "nx": "YES",
        "pic": "YES",
        "pie": "YES",
        "relro": "YES",
        "sp": "YES",
        "rpath": "YES",
        "fortify": "NO",
        "ftrapv": "NO",
        "strip": "YES",
        "aslr": "YES",
        "fvisibility": "NO",
        "fstackCheck": "N/A",
        "stackClash": "N/A",
        "dep": "N/A",
        "dynamicBase": "N/A",
        "highEntropyASLR": "N/A",
        "cfg": "N/A",
        "safeSEH": "N/A",
        "gs": "N/A",
        "authenticode": "N/A",
        "peStrip": "N/A",
        "mhPie": "N/A",
        "stackCanary": "N/A",
        "machoFortify": "N/A",
        "machoStrip": "N/A",
        "hardenedRuntime": "N/A",
        "libraryValidation": "N/A",
        "restrict": "N/A",
      },
    },
  ],
}
```

> 每文件 options 含全 29 key：本平台 key=YES/NO（或本平台内 N/A 如 fstackCheck），非本平台 key=N/A。后端导出 Sheet2 直接平铺 29 列，无需补齐。`averageRate` 留 `options` 内（标量），靠 Map 值过滤兼容（§2.5.5）。

**后端 → 前端 VO**（与 payload 同构）：概览 VO `overviewData[].key` + 8 透传字段 + 2 后端计算字段（`confirmedFiles`/`confirmationCoverage`）；文件详情 VO `fileDetails[].platform` + `rawOptions`（全 29 key）+ `options`（已备案项 FILED）。

---

## 2. 实现逻辑设计（7 处改造点）

> 行号对齐 `SecOptionScanServiceImpl.java` 现状（已核实）。改造点按数据流分组。

### 2.1 改造点 1：`buildOverviewOptions`（`:1064`）改数据驱动 + 透传 platform

**现状**：`for (String key : SecOptionConstants.ALL_OPTION_KEYS)` 迭代固定 14 项，从 `enrichedDet.get(key)` 取统计字段，组装 `OverviewOption`（无 name/description/platform）。

**改造**：

- 迭代源改为 `optionOrder`（优先，从 `overviewData.optionOrder` 解析；缺失回退 `options.keySet()` 过滤 Map 值，滤掉 `averageRate` 等标量；再缺失回退 `SecOptionConstants.ALL_OPTION_KEYS` legacy）。
- 每项 `OverviewOption` 透传 `name`/`description`/`platform`/`scanned`（从 `options[key]` 直取，缺则回退常量/推断）。
- `confirmedFiles`/`confirmationCoverage` 仍由后端从 `filingStats` 计算 append（不变）。

**关键判定**：

```java
// optionOrder 解析（优先 optionOrder，回退 keySet 过滤 Map 值，再回退 legacy 14）
List<String> order = resolveOptionOrder(rawOverview); // 见改造点 3
for (String key : order) {
  Object optObj = optionsMap.get(key);
  if (!(optObj instanceof Map)) continue; // Map 值过滤：滤掉 averageRate 等标量
  Map<String,Object> opt = (Map<String,Object>) optObj;
  // 透传 platform/name/description/scanned（缺则回退）
  String platform = opt.get("platform") instanceof String ? (String) opt.get("platform") : null;
  String name = opt.get("name") instanceof String ? (String) opt.get("name")
      : SecOptionConstants.OPTION_DISPLAY_NAMES.getOrDefault(key, key); // legacy 兜底
  String description = opt.get("description") instanceof String ? (String) opt.get("description")
      : SecOptionConstants.OPTION_DESCRIPTIONS.get(key); // legacy 兜底
  boolean scanned = !Boolean.FALSE.equals(opt.get("scanned")) && !opt.isEmpty();
  // totalFiles/applicableFiles/yesCount/rate 不变
  // confirmedFiles/confirmationCoverage 后端算（不变）
}
```

### 2.2 改造点 2：`buildFileSecOptionItem`（`:1182`）不补 UNSCANNED + 透传 platform

**现状**：`for (String key : SecOptionConstants.ALL_OPTION_KEYS)` 迭代固定 14 项，`rawOptions.get(key)` 缺失补 `UNSCANNED_VALUE`；VO 无 platform。

**改造（v6）**：

- **不再补 UNSCANNED**：插件 Node.js 合并层已把每文件 options 补齐为全 29 key（非本平台 key = N/A），后端直接渲染 `rawOptions`（按 `optionOrder` 序，缺则视为 N/A，但不补 UNSCANNED）。
- 透传 `platform`：从 `SecOptionScanFileDetailEntity.platform` 取（DB 列），写入 VO `FileSecOptionItem.platform`。
- `filedOptions`（已备案项）逻辑不变：仅保留已扫描且非 N/A 的项标记 FILED。

**关键判定**：

```java
// v6：直接渲染 rawOptions（插件已补全 29 key N/A），不补 UNSCANNED
Map<String,String> fullRawOptions = new LinkedHashMap<>();
for (String key : resolveOptionOrder(recordOverview)) { // 按 optionOrder 序
  String value = rawOptions.get(key);
  fullRawOptions.put(key, value != null ? value : SecOptionConstants.N_A_VALUE); // 缺失回退 N/A（不再 UNSCANNED）
}
// 透传 platform
.platform(detail.getPlatform())
```

> **注意**：legacy record 的 `raw_options` 仅 14 ELF key，`optionOrder` 缺失回退 `ALL_OPTION_KEYS` 14，每项 `rawOptions.get(key)` 命中 YES/NO/N/A（legacy 数据本就全 14 key），渲染与今天一致（零回归）。仅当 legacy 数据某 key 真缺失时回退 N/A（替代原 UNSCANNED），视觉上 N/A 与 UNSCANNED 对前端均为「未启用/不适用」，不影响展示语义。

### 2.3 改造点 3：`extractScanOptionsFromOverviewData`（`:1341`）改数据驱动

**现状**：`for (String key : SecOptionConstants.ALL_OPTION_KEYS) if (optionsMap.containsKey(key)) scanned.add(key)`，取 14 项交集，逗号分隔返回（用于概览 `scanOptions` 字段）。

**改造**：

- 迭代源改为 `optionOrder`（优先）/ `options.keySet()` 过滤 Map 值（回退）/ `ALL_OPTION_KEYS`（legacy 最终回退）。
- 输出实际产出 key 列表（29 key 中命中的子集），逗号分隔。
- `averageRate` 等标量自动滤掉（Map 值过滤）。

### 2.4 改造点 4：`enrichOverviewData`（`:1968`）+ `computeFilingCoverage`（`:2026`）改数据驱动

**现状（enrichOverviewData）**：`for (String key : SecOptionConstants.ALL_OPTION_KEYS)` 把 `options` 子对象提升到顶层 14 项扁平；未扫描项注入 `{"scanned": false}`。

**现状（computeFilingCoverage）**：`for (String key : SecOptionConstants.ALL_OPTION_KEYS)` 累加 `applicableFiles`，跳过 `scanned:false`。

**改造**：

- `enrichOverviewData`：迭代源改为 `optionOrder`/Map 值过滤；**删除对固定 14 注入 `scanned:false` 的逻辑**（v3 A 方案：插件显式发 `scanned`，后端不推断、不注入——数据驱动最后一点依赖消除）。v6 插件已为每文件补齐全 29 key（非本平台=N/A），后端不补 UNSCANNED。
- `computeFilingCoverage`：迭代源改为 `optionOrder`/Map 值过滤；累加 `applicableFiles`（`scanned` 非false 的项）；`averageRate` 标量滤掉。

**关键判定**：

```java
// enrichOverviewData（v6：不注入 scanned:false）
Map<String,Object> flat = new LinkedHashMap<>();
for (String key : resolveOptionOrder(original)) {
  Object optData = optionsMap.get(key);
  if (optData instanceof Map) {
    Map<String,Object> optMap = new LinkedHashMap<>((Map<String,Object>) optData);
    // rate 字符串化（-1 → N/A）不变
    flat.put(key, optMap);
  }
  // else：v6 插件已补齐全 29 key（非本平台=N/A），不注入 scanned:false（v6 删除）
}
// computeFilingCoverage（v6：迭代 optionOrder/Map 值）
for (String key : resolveOptionOrder(flatOverview)) {
  Object optData = flatOverview.get(key);
  if (!(optData instanceof Map)) continue; // Map 值过滤
  Map<String,Object> optMap = (Map<String,Object>) optData;
  if (Boolean.FALSE.equals(optMap.get("scanned"))) continue;
  // 累加 applicableFiles
}
```

### 2.5 改造点 5：`validateOptionKeys`（`:1802`）改 per-record 白名单

**现状**：`!SecOptionConstants.ALL_OPTION_KEYS.contains(key)` → 拒绝 `"扫描项不在合法范围"`（全局 14 白名单）。

**改造**：

- 改为接收 record 的合法 key 集（`optionOrder`/keySet 过滤 Map 值），per-record 校验。
- **legacy key 集定义统一**：`resolveValidKeys` 取值顺序为 ① `optionOrder`（v6 新 record）→ ② `options.keySet()` 过滤 Map 值（滤掉 `averageRate` 等标量值，取 key 对应 value 为 Map 的项）→ ③ `ALL_OPTION_KEYS`（legacy 14 ELF key 最终回退）。渲染集与备案白名单集共用同一 `resolveValidKeys` 函数，避免口径分叉。
- **key 集上限校验（上报入口）**：插件 payload 入库前（`saveScanResult`/`reportScanResult` 入口），校验 `optionOrder`/`options` 的 Map 值 key 数 ≤ 64，超限拒绝上报（HTTP 400，防止恶意 payload 无界放大导出列数）；单个 key 长度 ≤ 64 字符、仅允许 `[a-zA-Z0-9]` 格式。此校验与 §2.5 `validateOptionKeys`（filing 路径 per-record 白名单）互补：前者拦恶意上报，后者拦非法 filing 请求。
- 调用点（`saveFiling:1422`/`listFiling`/`listFilers:1832`）需先反查 record 的 `overviewData`，解析 `optionOrder`/keySet，传入 `validateOptionKeys`。
- server-side 权威：白名单来自存储的 `overviewData`（非客户端传入），SQL 安全不降级。

**关键判定**：

```java
// validateOptionKeys（v6：per-record 白名单）
private DataResult<Void> validateOptionKeys(List<String> optionKeys, Set<String> validKeys) {
  if (CollectionUtils.isEmpty(optionKeys)) return DataResult.successData(null);
  for (String key : optionKeys) {
    if (StrUtil.isBlank(key) || !validKeys.contains(key)) {
      return DataResult.failureMessage("扫描项不在合法范围: " + key);
    }
  }
  return DataResult.successData(null);
}
// 调用点：先反查 record overviewData，解析 optionOrder/keySet
Set<String> validKeys = resolveValidKeys(recordOverview); // optionOrder 或 keySet 过滤 Map 值
validateOptionKeys(keys, validKeys);
```

### 2.6 改造点 6：导出 Sheet1 `buildOptionRows`（`:2336`）加 platform 列

**现状**：`for (String key : SecOptionConstants.ALL_OPTION_KEYS)` 组装 `SecOptionOptionExcelRow`（7 列：optionName/description/yesCount/applicableFiles/rate/confirmedFiles/confirmationCoverage），列名取 `OPTION_DISPLAY_NAMES`。

**改造**：

- 迭代源改为 `optionOrder`/Map 值过滤（29 key）。
- `SecOptionOptionExcelRow` 加 `platform` 字段（`@ExcelProperty("平台")`），取 `options[key].platform`。
- `optionName`/`description` 优先取 `options[key].name`/`description`（pass-through），缺则回退 `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`（legacy 兜底）。

**VO 改造**：`SecOptionOptionExcelRow` 加 `private String platform;`（`@ExcelProperty("平台")`，置于 `description` 之后或 `optionName` 之后，列序按设计）。

### 2.7 改造点 7：导出 Sheet2 `buildFileResultRows`（`:2380`）加 file platform + 29 列平铺 + NO 标红

**现状**：`for (String key : SecOptionConstants.ALL_OPTION_KEYS)` 固定 14 列，`setOptionCell(row, col, value)` 按 switch 写 14 字段；`SecOptionFileResultExcelRow` 固定 14 选项字段；`resolveFileCellColor` 已对 NO 标 COLOR_RED（但 14 列固定）。

**改造（v6）**：

- **加文件 platform 列**：`SecOptionFileResultExcelRow` 加 `@ExcelProperty("平台") private String platform;`（置于 `filePath` 之后），取 `detail.getPlatform()`。
- **29 列平铺**：`SecOptionFileResultExcelRow` 从固定 14 选项字段扩展为 29 选项字段（按 `optionOrder` 序：ELF 14 + PE 8 + Mach-O 7），或改用动态列写入（POI/XSSF 直接写 Cell，表头按 `optionOrder` + `options[key].name`）。
- **NO 标红**：复用现有 `resolveFileCellColor`（NO → COLOR_RED）；确保 29 列每格均应用颜色样式（POI/XSSF `CellStyle` setFont 红色或 fillForegroundColor 红色填充）。
- 单元格取值：`rawOptions.get(key)`，缺失回退 N/A（不再 `--`，与 v6 N/A 统一）；命中备案附加 `（已备案）` 后缀（不变）。

**实现选择**（二选一，P2 编码时定）：

- **方案 A（扩展 VO）**：`SecOptionFileResultExcelRow` 加 29 选项字段（bindNow/.../restrict），`@ExcelProperty` 注解表头取 `options[key].name`（需动态表头，EasyExcel 注解模式静态表头不适用）→ 改用 POI/XSSF 直接写表头 + Cell。
- **方案 B（动态列模型）**：`SecOptionFileResultExcelRow` 仅保留 fileName/filePath/platform + `List<String> optionValues`（29 值），导出时按 `optionOrder` 写表头 + 逐格写值 + 应用颜色样式。

> 推荐**方案 B**（动态列模型）：29 列表头需按 `options[key].name` 动态生成（行业标准 name 可跨平台同名如 PIE/STRIP/ASLR，需加平台后缀区分「PIE (ELF)」「PIE (Mach-O)」），静态注解无法表达；动态写入更灵活。

---

## 3. 类设计

### 3.1 DTO 改造

**`SecOptionScanReportDTO.SecOptionFileDetailDTO`**（`:172`）：

```java
public static class SecOptionFileDetailDTO {
  private String filePath;
  private String fileName;
  private String platform; // 新增：文件平台 elf/pe/macho（插件魔数判定）
  private Map<String, String> options; // 全 29 key 补齐（插件补 N/A）
  // getter/setter 加 platform
}
```

### 3.2 Entity 改造

**`SecOptionScanFileDetailEntity`**：

```java
@TableField("platform")
private String platform; // 新增：文件平台 elf/pe/macho（落库）
```

### 3.3 VO 改造

**`SecOptionOverviewVO.OverviewOption`**（`:228`）：

```java
public static class OverviewOption {
  private String key;
  private String name;        // 新增：pass-through（缺则 legacy 回退）
  private String description; // 新增：pass-through（缺则 legacy 回退）
  private String platform;    // 新增：pass-through（elf/pe/macho）
  private boolean scanned;
  private Integer totalFiles;
  private Integer applicableFiles;
  private Integer yesCount;
  private String rate;
  private Integer confirmedFiles;       // 后端算（不变）
  private String confirmationCoverage;  // 后端算（不变）
  // getter/setter 加 name/description/platform
}
```

**`SecOptionFileDetailVO.FileSecOptionItem`**（`:122`）：

```java
public static class FileSecOptionItem {
  private String filePath;
  private String fileName;
  private String platform; // 新增：透传 detail.platform
  private Map<String, String> options;     // 已备案项 FILED（不变）
  private Map<String, String> rawOptions;  // 全 29 key（插件补 N/A，后端不补 UNSCANNED）
  // getter/setter 加 platform
}
```

**`SecOptionOptionExcelRow`**（Sheet1）：

```java
@Data
public class SecOptionOptionExcelRow {
  @ExcelProperty("安全编译选项") private String optionName;
  @ExcelProperty("描述") private String description;
  @ExcelProperty("平台") private String platform; // 新增
  @ExcelProperty("满足数") private Integer yesCount;
  @ExcelProperty("实际参与数") private Integer applicableFiles;
  @ExcelProperty("检测结果（覆盖率）") private String rate;
  @ExcelProperty("已备案文件数") private Integer confirmedFiles;
  @ExcelProperty("备案后结果（覆盖率）") private String confirmationCoverage;
}
```

**`SecOptionFileResultExcelRow`**（Sheet2）—— 方案 B（动态列模型）：

```java
@Data
public class SecOptionFileResultExcelRow {
  @ExcelProperty("文件名") private String fileName;
  @ExcelProperty("文件路径") private String filePath;
  @ExcelProperty("平台") private String platform; // 新增
  // 29 选项列改为动态写入（POI/XSSF 直接写 Cell），表头按 optionOrder + options[key].name
  // 或保留 29 个 @ExcelProperty 字段（静态表头，name 跨平台同名需加平台后缀）
  // P2 编码时定方案 A/B
}
```

### 3.4 常量保留（legacy 兜底）

**`SecOptionConstants`**：`ALL_OPTION_KEYS`（14 ELF key）+ `OPTION_DISPLAY_NAMES`/`OPTION_DESCRIPTIONS`（旧 name：SP/NO Rpath/Fstackcheck 等）**保留作 legacy 回退**，不删。legacy record（无 `optionOrder`、`options[key]` 无 `name`/`description`/`platform`/`scanned`）渲染时回退此常量。

### 3.5 新增辅助方法（SecOptionScanServiceImpl）

```java
// 解析 optionOrder（优先 optionOrder 数组，回退 options.keySet() 过滤 Map 值，再回退 ALL_OPTION_KEYS legacy）
private List<String> resolveOptionOrder(Map<String,Object> rawOverview);

// 解析合法 key 集（用于 validateOptionKeys per-record 白名单）
private Set<String> resolveValidKeys(Map<String,Object> recordOverview);
```

---

## 4. 数据模型设计

### 4.1 `sec_option_scan_record`（概览记录）—— 零 schema 变化

`overview_data` 是 MySQL `json` 类型，新增 `optionOrder`（29 key 数组）+ `options[key]` 8 字段（含 `name`/`description`/`platform`/`scanned`）+ 保留 `averageRate`（在 options 内）+ `failedCount`/`failedFiles`——全是 JSON 结构变化，json 列自动吸收。**零 schema 迁移**。

**实测存量**（§2.5.2）：`overview_data` = `{"options":{"nx":{...},"averageRate":22.22,...},"failedCount":0,"failedFiles":[],"totalScannedFiles":15}`。新 record 增 `optionOrder` + 每选项 8 字段；legacy record 无 `optionOrder`、4 字段，回退常量。

### 4.2 `sec_option_scan_file_detail`（文件明细）—— ADD 1 列 platform

```sql
ALTER TABLE sec_option_scan_file_detail
  ADD COLUMN platform varchar(16) DEFAULT NULL COMMENT '文件平台 elf/pe/macho（插件魔数判定）'
  AFTER file_name;
```

- **Liquibase precondition**：changeSet 须加 `precondition`（`columnExists` 时 `MARK_RAN`），避免 BETA 已有该列时重复执行报错：
  ```xml
  <preConditions onFail="MARK_RAN">
    <not><columnExists tableName="sec_option_scan_file_detail" columnName="platform"/></not>
  </preConditions>
  ```
- `options`/`raw_options` 两列不变（仍纯 key→value，全 29 key 补齐 N/A）。
- `platform` 由插件上报、后端 pass-through 落库；legacy record 该列 NULL（前端按空处理）。
- **platform 入参校验**：DTO 落库前归一化为小写（`elf`/`pe`/`macho`），非法值置 null（不拒绝上报，避免阻断扫描流程）；长度 ≤16 字符。
- **净 schema 迁移：1 列**（§2.5.3 ②）。

### 4.3 `sec_option_filing`（备案）—— 零 schema 变化

`option_key` varchar(64) + `filing_key_hash`（含 optionKey 的 SHA-256）天然支持任意 key；14 项限制纯应用层（`validateOptionKeys`）。白名单改 per-record（按 record `optionOrder`/keySet 校验）= 纯应用层，**零迁移**（§2.5.3 ③）。

### 4.4 averageRate 前向兼容（§2.5.5）

`averageRate` 留 `options` 内（number，与 ELF 脚本字节不变一致）；后端迭代 `options` 作 option 项时通过「Map 值过滤」（`value instanceof Map`）滤掉标量。四象限兼容：

| 场景                   | averageRate 位置     | 迭代行为                                                      | 结果 |
| ---------------------- | -------------------- | ------------------------------------------------------------- | ---- |
| legacy record + 新后端 | options 内（number） | optionOrder 缺失 → 回退 keySet 过滤 Map 值 → averageRate 滤掉 | ✓    |
| 新 record + 新后端     | options 内（number） | 迭代 optionOrder（不含 averageRate）                          | ✓    |
| 新 record + 旧后端     | options 内（number） | 旧 ALL_OPTION_KEYS ∩ options → averageRate 不在 14 内 → 滤掉  | ✓    |
| legacy record + 旧后端 | options 内（number） | 同上                                                          | ✓    |

---

## 5. 性能设计

| 维度         | 影响                                       | 缓解                                                                                  |
| ------------ | ------------------------------------------ | ------------------------------------------------------------------------------------- |
| 概览渲染     | 迭代 29 key（vs 14），每 key 多透传 3 字段 | Map 查表 O(1)，可忽略                                                                 |
| 文件详情渲染 | 每文件 rawOptions 29 entry（vs 14）        | LinkedHashMap 遍历 O(n)，可忽略                                                       |
| 导出 Sheet1  | 29 行（vs 14）+ platform 列                | 行数翻倍，可忽略                                                                      |
| 导出 Sheet2  | 29 列平铺（vs 14）+ 颜色样式应用           | POI/XSSF CellStyle 缓存（复用现有 `FormulaGuardStyleApplier` 模式），避免逐格创建样式 |
| 备案白名单   | per-record 反查 overviewData 解析 keySet   | record 已在 saveFiling 反查（`scanRecord`），复用；keySet 解析 O(n)                   |
| payload 体积 | fileDetails 每文件 29 entry（vs 8-14）     | 体积增大但 JSON 解析 O(n)，可接受；网络传输压缩                                       |

**无性能瓶颈**：所有改造均为 O(n) 线性迭代，n=29（key 数）/ 43458（file_detail 存量），均在毫秒级。

---

## 6. API 接口设计

### 6.1 上报接口（不变）

`POST /sec-option/report`（OIDC 路径 `/action-api/build-artifact/sec-option/report`）：

- 入参 `SecOptionScanReportDTO`：`overviewData` Map（json 吸收新字段）、`fileDetails[].platform`（新增）、`fileDetails[].options`（全 29 key 补齐）。
- DTO 加 `platform` 字段后，Jackson 自动反序列化；存储 `JSON.toJSONString(overviewData)` / `raw_options` blob 不变（json 吸收）。
- 落库 `platform` 列：`SecOptionScanFileDetailEntity.platform = dto.platform`。

### 6.2 概览接口（改数据驱动）

`GET /sec-option/overview`：

- 返回 `SecOptionOverviewVO`，`records[].overviewData` 为 `List<OverviewOption>`（29 项，按 `optionOrder`）。
- 每项 8 透传字段（`key`/`name`/`description`/`platform`/`scanned`/`totalFiles`/`applicableFiles`/`yesCount`/`rate`）+ 2 后端计算字段（`confirmedFiles`/`confirmationCoverage`）。
- `scanOptions` 字段：实际产出 key 逗号分隔（29 中命中的子集）。

### 6.3 文件详情接口（改数据驱动 + 透传 platform）

`GET /sec-option/file-detail`：

- 返回 `SecOptionFileDetailVO`，`fileDetails[].platform`（透传 DB 列）、`rawOptions`（全 29 key，插件补 N/A，后端不补 UNSCANNED）、`options`（已备案项 FILED）。
- 列序按 `optionOrder` 29 key。

### 6.4 导出接口（v6 增量）

`POST /sec-option/export`：

- **Sheet1「扫描概述」**：每选项行含 `platform` 列（取 `options[key].platform`），29 行按 `optionOrder`，列名 `optionName` 优先取 `options[key].name`（缺则 legacy 回退）。
- **Sheet2「文件扫描结果」**：文件 platform 列 + 29 选项列平铺（按 `optionOrder`，表头取 `options[key].name` + 平台后缀如「PIE (ELF)」「PIE (Mach-O)」区分同名）+ NO 值单元格红色字体/填充（POI/XSSF，复用 `resolveFileCellColor` COLOR_RED）；YES 正常色、N/A 灰色。

### 6.5 备案接口（per-record 白名单）

`POST /sec-option/filing/save`、`GET /sec-option/filing/list`、`GET /sec-option/filers`：

- `validateOptionKeys` 改为接收 record 合法 key 集（`optionOrder`/keySet 过滤 Map 值），per-record 校验。
- 29 key 内合法、notarization（已去）或任意字符串拒绝。
- SQL 安全：`option_key` 仍走参数化查询（MyBatis `#{}`），白名单在应用层拦截，不降级。

---

## 7. 安全设计

### 7.1 per-record 白名单 SQL 安全（§2.2）

`validateOptionKeys` 从全局 14 白名单改为 per-record（按 record `overviewData.optionOrder`/keySet 校验）：

- **server-side 权威**：合法 key 集来自存储的 `overviewData`（非客户端传入），客户端无法注入任意 key 进白名单。
- **SQL 安全不降级**：`option_key` 仍走 MyBatis 参数化查询（`#{optionKey}`），白名单在应用层拦截非法 key，与原 14 项白名单同等安全。
- **调用点**：`saveFiling:1422`/`listFiling`/`listFilers:1832` 三处均先反查 record overviewData 再校验。

### 7.2 optionOrder/keySet server-side 权威

`optionOrder`（29 key 序）由插件上报、存储在 `overview_data` json 内；后端迭代时从存储解析（不从客户端请求取），server-side 权威。客户端无法通过修改请求影响列序或白名单。

### 7.3 platform 字段安全

`platform` 由插件上报、后端 pass-through 落库，属于**客户端可控字段**（非 server-side 权威）。安全措施：

- **DTO 校验**：`platform` 落库前归一化为小写（`elf`/`pe`/`macho`），非枚举值置 null（不拒绝上报，避免阻断扫描流程）。
- **展示层无注入面**：`platform` 仅用于前端表格列展示和 Excel 导出单元格文本，不参与 SQL 查询条件（filing 查询按 `option_key` 过滤，不按 `platform`），无注入风险。
- **存储安全**：落库 `varchar(16)` 走 MyBatis 参数化查询（`#{platform}`），无 SQL 注入风险。
- **导出安全**：`platform` 值通过 POI CellStyle 写入单元格文本，受 `FormulaGuardStyleApplier` 公式注入守卫保护（与 `optionName` 同等保护）。

### 7.4 averageRate Map 值过滤

`averageRate` 留 `options` 内（标量），后端迭代时通过「Map 值过滤」（`value instanceof Map`）滤掉。防止标量元数据被误当作 option 项渲染或进入白名单。

### 7.5 导出 NO 标红无安全影响

Sheet2 NO 值单元格红色字体/填充为展示层样式（POI/XSSF CellStyle），不影响数据完整性或导出安全性。`FormulaGuardStyleApplier` 公式注入守卫仍生效（v6 不改）。

---

## 8. 演进决策记录

- v6 终稿：去 notarization + 文件详情 N/A 补齐 + 导出平台属性/标红——本设计 §1.2/§2/§4。
- v5：option.platform + 行业 name——`overviewData.options[key]` 8 字段定义见 §1.2。
- v4：29 key 互斥（去 notarization 前 30，v6 去 1）——key 目录见 §1.3。
- v3：pass-through + 自描述同构——核心原则见 §1.1。
- DB schema：file_detail ADD platform 1 列 + record/filing 零迁移见 §4.2。
- averageRate 兼容：Map 值过滤机制见 §7.4。

---

## 9. 与 design-review.html 一致性声明

本 design.md 与同目录 `design-review.html` 属实一致：

- 背景（插件扩三端 v6 + 后端 pass-through）一致。
- 决策点（pass-through 数据驱动 + v6 增量）一致。
- schema（file_detail ADD platform 1 列）一致。
- 前向兼容（averageRate Map 值过滤 + legacy 兜底）一致。
- 跨仓协同（协议两端同构 + Issue 76）一致。
- v6 对后端（透传 platform + 不补 UNSCANNED + 导出 platform/标红）一致。
- 验收风险（回归面大 + EasyExcel 动态列 + per-record 白名单）一致。
