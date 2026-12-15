# Design: winmac-binary-sec-option-scan（openlibing-cicd-web 前端 v6）

> 关联 Issue: https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> 关联后端设计: `spec/openlibing-cicd/task_design/winmac-binary-sec-option-scan/design.md`（后端 v6 终稿）
> 关联插件设计: `spec/security-compilation-options-action/task_design/winmac-binary-sec-option-scan/design.md`（插件 v6）

## 1. 方案设计

### 1.1 总体方案：数据驱动渲染，适配 v6 pass-through 协议

前端从「固定 14 项 ELF 选项 + 前端常量驱动」改为「后端 `overviewData` 数据驱动渲染」，适配后端 v6 pass-through 协议（ELF 14 + PE 8 + Mach-O 7 = 29 key，每项带 `platform` 归属字段）。

核心原则：

- **选项列表不再前端固定**：列顺序、选项名、描述、平台归属均由后端 `overviewData` 数组决定；前端 `constants.ts` 仅作 legacy 兜底（后端 payload 精简时 fallback 到本地常量）。
- **平台字段透传展示**：每个选项和每个文件都有 `platform` 字段（elf/pe/macho），前端在所有表格（概览/文件详情/备案列表）中新增平台列。
- **scanned 过滤**：`overviewData` 中 `scanned === false` 的选项不展示（扫描项数精度：Mach-O-only 扫描 → 7 项而非 29 项）。
- **NO 标红 / YES 标绿**：文件详情矩阵中 NO 红色加粗、YES 绿色加粗、N/A 灰色，直观区分满足/不满足/不适用。

### 1.2 与后端协议契约

后端 pass-through 后，`overviewData` 每项结构：

```typescript
interface OverviewOption {
  key: string; // 选项 key（如 bindNow, dep, mhPie）
  name: string; // 选项展示名（如 BIND_NOW, DEP, PIE）
  description: string; // 选项描述
  platform: string; // 平台归属（elf / pe / macho）
  scanned: boolean; // 是否实际扫描（false = 该平台无文件）
  totalFiles: number; // 总文件数（该平台扫描的文件总数）
  applicableFiles: number; // 实际参与数（适用该选项的文件数）
  yesCount: number; // 满足数（YES 的文件数）
  rate: number | string; // 覆盖率 = yesCount / applicableFiles（-1 = N/A）
  confirmedFiles: number; // 已备案文件数（后端计算）
  confirmationCoverage: number | string; // 备案后覆盖率（后端计算）
}
```

文件详情 `fileDetails` 每项结构：

```typescript
interface FileDetail {
  filePath: string;
  fileName: string;
  platform: string; // 文件平台（elf/pe/macho，v6 新增）
  rawOptions: Record<string, string>; // 原始扫描值（YES/NO/N/A/UNSCANNED）；v6 插件补齐全 29 key（非本平台=N/A），legacy 仅本平台 key
  options: Record<string, string>; // 已备案项（值为 FILED）
}
```

### 1.3 改动范围（6 个文件）

| 文件                    | 改动要点                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| ----------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `PackageDetailView.vue` | 概览表格新增平台列；扫描项数/总文件数改为可点击 `el-link` 弹出矩阵；选项名用 `getOptionLabel` 替代 `getMeta().name`；rate 点击传 `optionKey` 参数（单选项弹窗）；`summaryRows` 复用 `scannedOptions` 单一过滤源                                                                                                                                                                                                                                          |
| `FileDetailDialog.vue`  | 文件详情矩阵新增平台列；NO 红色/YES 绿色/N/A 灰色高亮；`filterOptionKey` prop 支持单选项弹窗（只展示该选项列）；`scannedOptions` 过滤 `scanned !== false`；`resolveFilePlatform` 推导文件平台（优先 `row.platform`，fallback 从 rawOptions 找首个 YES/NO 选项的 platform）；`getCell` 跨平台选项推导 N/A；`optionValueOptions` 移除 N/A 筛选项（前端 getCell 合成的 N/A 不在 rawOptions 中，后端按 raw_options 过滤会漏掉这部分，导致筛 N/A 结果不完整） |
| `PackageDetailPage.vue` | `handleOpenMatrix` 接收 `optionKey` 参数传给 `FileDetailDialog` 的 `filterOptionKey` prop                                                                                                                                                                                                                                                                                                                                                                |
| `FilingListView.vue`    | 备案列表新增平台列；`optionMetaMap` 从 `overviewData` 动态构建（含 name/description/platform）；`secOptionOptions` 从 `overviewData` 动态构建（全 29 key），fallback `SEC_OPTIONS` 14；跨平台同名选项追加平台后缀消歧（如 `ASLR (elf)` / `ASLR (pe)`）                                                                                                                                                                                                   |
| `constants.ts`          | 新增 `V6_EXTRA_OPTIONS`（PE 8 + Mach-O 7）；合并为 `ALL_OPTIONS_MAP`（全 29 key）；新增 `getOptionPlatform`、`normalizePlatform`、`getOptionLabel`；移除 `SEC_OPTION_KEYS`（死导出）、`SEC_OPTION_MAP`（被 `ALL_OPTIONS_MAP` 替代）、`V6_OPTION_ORDER`（列顺序由 `overviewData` 决定）                                                                                                                                                                   |
| `vite.config.ts`        | 移除死代码变量；`loadEnv` 从顶层解构 import 改为单独 import（仍在使用，非移除）；dev server `host`/`origin` 改为 `localhost`/`localhost:5174`；新增 `/gateway/openlibing-cicd` 代理（默认 `localhost:8077`）                                                                                                                                                                                                                                             |

## 2. 实现逻辑设计

### 2.1 改造点 1：概览表格平台列 + 可点击弹窗（`PackageDetailView.vue`）

**平台列**：在概览表格首列新增 `el-table-column label="平台"`，取值优先 `item.platform`（后端返回），fallback `getOptionPlatform(item.key)`（本地常量推导）。

**可点击弹窗**：

- 扫描项数 `{{ row.optionCount ?? scannedOptions.length }} 项` 改为 `el-link @click="emit('open-matrix')"`
- 总文件数 `{{ row.totalScannedFiles ?? '--' }}` 改为 `el-link @click="emit('open-matrix')"`
- 覆盖率 `rate` 点击改为 `emit('open-matrix', item.key)`（传 optionKey，弹出单选项矩阵）

**emit 签名变更**：`(e: 'open-matrix', optionKey?: string): void`

### 2.2 改造点 2：文件详情矩阵平台列 + YES/NO 高亮（`FileDetailDialog.vue`）

**平台列**：新增 `el-table-column prop="platform" label="平台"`，取值 `resolveFilePlatform(row)`。

**`resolveFilePlatform` 推导逻辑**：

1. 优先 `row.platform`（v6 后端返回）→ `normalizePlatform` 归一化
2. fallback：遍历 `scannedOptions`，从 `rawOptions` 找首个 `YES`/`NO` 选项，取该选项的 platform
3. 均无 → 返回空字符串（显示 `--`）

**性能优化**：`fetchData` 时预计算 `row._resolvedPlatform`，避免 `getCell` 每个单元格重复推导 29 次。

**YES/NO 高亮**：

```css
.no-value {
  color: #f56c6c;
  font-weight: 600;
} /* NO 红色 */
.yes-value {
  color: #67c23a;
  font-weight: 600;
} /* YES 绿色 */
.na-text {
  /* N/A 灰色，复用既有样式 */
}
```

### 2.3 改造点 3：单选项弹窗 filterOptionKey（`FileDetailDialog.vue` + `PackageDetailPage.vue`）

**场景**：用户点击概览表格某选项的覆盖率 → 弹出矩阵只展示该选项列 + 只展示实际参与文件（YES/NO）。

**实现**：

- `PackageDetailPage` 新增 `currentOptionKey` ref，`handleOpenMatrix(optionKey)` 设置后传给 `FileDetailDialog` 的 `filterOptionKey` prop
- `FileDetailDialog.scannedOptions` 在 `filterOptionKey` 设了时只保留该 key
- `buildOptionFilters` 在 `filterOptionKey` 设了且用户未手动操作过滤时自动补 `['YES', 'NO']`（排除 N/A/未扫描，只展示实际参与文件）
- 用「filterObj 中是否存在该 option 键」区分「初次打开」与「用户主动清空」：键不存在 → 自动补；键存在但空数组 → 尊重用户选择不补

### 2.4 改造点 4：跨平台 N/A 推导（`FileDetailDialog.vue`）

**问题**：矩阵展示全 29 key 列。v6 插件为每文件补齐全 29 key（非本平台=N/A），legacy `rawOptions` 仅含本平台 key。两种情况下非本平台 key 都应显示 N/A 而非 `--`（未扫描）。

**`getCell` 逻辑**：

1. `raw = row.rawOptions[key]`，`hasRaw = raw !== undefined && raw !== null && raw !== UNSCANNED_VALUE`
   - `hasRaw` 为 true（值为 YES/NO/N/A）→ 直接返回 `{ raw, effective, filed }`
   - `hasRaw` 为 false（值为 undefined/null/UNSCANNED）→ 进入步骤 2
2. `raw` 无有效值时：
   - 取选项 platform（`optionMetaMap[key].platform` 或 `getOptionPlatform(key)`）
   - 取文件 platform（`row._resolvedPlatform`）
   - 两者均有且不同 → 返回 `{ raw: 'N/A' }`（非本平台，不适用）
   - 否则 → 返回 `{ unscanned: true }`（同平台但未上报，显示 `--`）

### 2.5 改造点 5：备案列表动态选项 + 平台后缀消歧（`FilingListView.vue`）

**`optionMetaMap`**：从 `overviewData` 构建 `optionKey → { name, description, platform }` 映射，fallback 到 `getSecOptionMeta` 本地常量。

**`secOptionOptions`**：

- 从 `overviewData` 过滤 `scanned !== false` 项构建
- fallback `SEC_OPTIONS` 14（overviewData 为空时）
- label 追加平台后缀：`ASLR (elf)` / `ASLR (pe)` / `PIE (elf)` / `PIE (macho)` 消歧

### 2.6 改造点 6：constants.ts 全 29 key catalog + 平台工具函数（`constants.ts`）

**`V6_EXTRA_OPTIONS`**：PE 8（dep/dynamicBase/highEntropyASLR/cfg/safeSEH/gs/authenticode/peStrip）+ Mach-O 7（mhPie/stackCanary/machoFortify/machoStrip/hardenedRuntime/libraryValidation/restrict）。

**`ALL_OPTIONS_MAP`**：合并 `SEC_OPTIONS`（ELF 14）+ `V6_EXTRA_OPTIONS`（PE 8 + Mach-O 7）= 全 29 key 查找表。

**新增函数**：

- `getOptionPlatform(key)` → 返回选项平台归属（elf/pe/macho）
- `normalizePlatform(platform)` → 大小写折叠 + 别名映射（`ELF`→`elf`、`Mach-O`→`macho`、`Windows`→`pe` 等）
- `getOptionLabel(key, fallbackName?)` → 返回带平台后缀的展示名（`PIE (elf)`、`DEP (pe)`）

**删除**：

- `SEC_OPTION_KEYS`（数据驱动后无消费者）
- `SEC_OPTION_MAP`（被 `ALL_OPTIONS_MAP` 替代）
- `V6_OPTION_ORDER`（列顺序由 `overviewData` 数组决定，不再前端固定）

## 3. 数据流设计

### 3.1 数据流

```
后端 overviewData (29 key, 含 platform/scanned)
  ↓
PackageDetailView.scannedOptions (过滤 scanned !== false)
  ↓
summaryRows (复用 scannedOptions，单一过滤源)
  ↓
概览表格渲染 (平台列 + 选项名 + 覆盖率可点击)

用户点击覆盖率 → emit('open-matrix', optionKey)
  ↓
PackageDetailPage.handleOpenMatrix(optionKey) → currentOptionKey
  ↓
FileDetailDialog.filterOptionKey → 只展示该选项列
  ↓
fetchData → metricsCodeFileDetail API → fileDetails (含 platform + rawOptions)
  ↓
预计算 _resolvedPlatform → getCell 跨平台 N/A 推导
  ↓
矩阵渲染 (平台列 + YES 绿/NO 红/N/A 灰)
```

### 3.2 legacy 兼容

- legacy record（仅 14 ELF key）：`overviewData` 只含 14 项，`scannedOptions` 过滤后概览表格展示 14 行（每行一个选项）、文件详情矩阵展示 14 列（每列一个选项），PE/Mach-O 行/列不出现
- legacy `rawOptions` 仅 14 ELF key：PE/Mach-O key 不在 `scannedOptions` 中，`getCell` 不处理（`getCell` 的跨平台 N/A 推导仅对 v6 record 的全 29 key 场景生效：scannedOptions 含 PE/Mach-O key 时，rawOptions 中非本平台 key 缺值 → 按 platform 推导 N/A）
- legacy `platform` 字段为 null：`resolveFilePlatform` fallback 从 rawOptions 推导（ELF 文件首个 YES/NO 选项 → platform=elf）

## 4. 安全设计

- 前端仅展示后端返回的数据，不执行任何用户输入解析
- `normalizePlatform` 对平台字符串做小写折叠 + 白名单别名映射，不会引入注入风险
- 文件路径展示沿用既有 `filePath` 渲染（后端已脱敏）

## 5. 测试设计

### 5.1 验证策略

| 验证项           | 方法                                                                            |
| ---------------- | ------------------------------------------------------------------------------- |
| 29 key 全展示    | 上传 mutilple.zip（ELF+PE+Mach-O 混合），确认概览表格 29 行（filtered scanned） |
| scanned 过滤精度 | Mach-O-only 扫描 → 概览表格 7 行（非 29 行）                                    |
| 平台列正确       | ELF 文件 platform=elf、PE 文件 platform=pe、Mach-O 文件 platform=macho          |
| YES/NO 高亮      | 文件详情矩阵 NO 红色、YES 绿色、N/A 灰色                                        |
| 单选项弹窗       | 点击某选项覆盖率 → 矩阵只展示该列 + 只展示 YES/NO 文件                          |
| 跨平台 N/A       | PE 文件的 ELF 选项列显示 N/A（非 `--`）                                         |
| legacy 兼容      | 历史 record（14 ELF key）展示 14 行，无 PE/Mach-O 列                            |
| 备案列表平台后缀 | 跨平台同名选项显示 `ASLR (elf)` / `ASLR (pe)` 消歧                              |

### 5.2 覆盖率

前端仓无既有单元测试基线（vitest 在 WSL 环境下 rollup 原生依赖缺失），本次改动以 `vue-tsc` type-check + 页面手工验证替代。type-check 全部通过。

## 6. 性能设计

- `_resolvedPlatform` 预计算：`fetchData` 时为每行缓存 `_resolvedPlatform`，避免 `getCell` 每个单元格（29 列 × N 行）重复调用 `resolveFilePlatform`，从 O(29×N) 降为 O(N)
- `optionMetaMap` computed 缓存：`overviewData` 变化时才重新构建，避免每次渲染重复遍历
- `scannedOptions` 过滤后列数减少：只展示 `scanned !== false` 的列，减少 DOM 节点

## 7. 验收标准

- [x] 概览表格新增平台列，正确显示 elf/pe/macho
- [x] 扫描项数/总文件数可点击弹出文件详情矩阵
- [x] 覆盖率可点击弹出单选项矩阵（只展示该选项列 + YES/NO 文件）
- [x] 文件详情矩阵新增平台列
- [x] 文件详情矩阵 NO 红色 / YES 绿色 / N/A 灰色
- [x] 跨平台选项显示 N/A（非 `--`）
- [x] scanned=false 选项不展示（扫描项数精度）
- [x] 备案列表新增平台列 + 跨平台同名选项平台后缀消歧
- [x] 选项名展示用后端返回的 name（非 key），fallback 本地常量
- [x] legacy record 兼容（14 ELF key 正常展示，零回归）
- [x] `vue-tsc` type-check 通过
- [x] pre-commit（Prettier + ESLint）通过
