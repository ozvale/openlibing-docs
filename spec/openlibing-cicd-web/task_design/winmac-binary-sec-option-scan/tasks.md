# Tasks: winmac-binary-sec-option-scan（openlibing-cicd-web 前端 v6）

> 关联 Issue: https://gitcode.com/openlibing/security-compilation-options-action/issues/76
> 关联 PR: https://gitcode.com/openlibing/openlibing-cicd-web/pulls/217（已合入）

## 实现步骤

### 阶段 1：constants.ts 全 29 key catalog

- [x] 新增 `V6_EXTRA_OPTIONS`（PE 8 + Mach-O 7），补齐全 29 key
- [x] 合并为 `ALL_OPTIONS_MAP`（ELF 14 + PE 8 + Mach-O 7）
- [x] 新增 `getOptionPlatform(key)` — 返回选项平台归属
- [x] 新增 `normalizePlatform(platform)` — 大小写折叠 + 别名映射
- [x] 新增 `getOptionLabel(key, fallbackName?)` — 带平台后缀的展示名
- [x] 删除 `SEC_OPTION_KEYS`（数据驱动后无消费者）
- [x] 删除 `SEC_OPTION_MAP`（被 `ALL_OPTIONS_MAP` 替代）
- [x] 删除 `V6_OPTION_ORDER`（列顺序由 overviewData 决定）

### 阶段 2：PackageDetailView.vue 概览表格

- [x] 新增平台列（`item.platform || getOptionPlatform(item.key)`）
- [x] 选项名用 `getOptionLabel(item.key, item.name)` 替代 `getMeta(item.key)?.name`
- [x] 描述用 `item.description || getMeta(item.key)?.description`
- [x] 扫描项数改为 `el-link @click="emit('open-matrix')"`
- [x] 总文件数改为 `el-link @click="emit('open-matrix')"`
- [x] 覆盖率点击改为 `emit('open-matrix', item.key)`（传 optionKey）
- [x] `summaryRows` 复用 `scannedOptions`（单一过滤源）
- [x] emit 签名改为 `(e: 'open-matrix', optionKey?: string): void`

### 阶段 3：FileDetailDialog.vue 文件详情矩阵

- [x] 新增平台列（`resolveFilePlatform(row)`）
- [x] `resolveFilePlatform` 推导逻辑：`row.platform` → fallback rawOptions 首个 YES/NO 选项 platform
- [x] `fetchData` 预计算 `row._resolvedPlatform`（性能优化）
- [x] `getCell` 跨平台 N/A 推导（选项 platform ≠ 文件 platform → N/A）
- [x] NO 红色高亮 `.no-value { color: #f56c6c }`
- [x] YES 绿色高亮 `.yes-value { color: #67c23a }`
- [x] `filterOptionKey` prop 支持单选项弹窗
- [x] `scannedOptions` 在 filterOptionKey 设了时只保留该 key
- [x] `optionValueOptions` 移除 N/A 筛选项
- [x] `buildOptionFilters` 自动补 YES/NO（filterOptionKey 设了且用户未操作时）

### 阶段 4：PackageDetailPage.vue 弹窗控制

- [x] 新增 `currentOptionKey` ref
- [x] `handleOpenMatrix(optionKey?)` 设置 currentOptionKey
- [x] `FileDetailDialog` 传入 `:filter-option-key="currentOptionKey"`

### 阶段 5：FilingListView.vue 备案列表

- [x] 新增平台列（`optionMetaMap[item.optionKey]?.platform || getOptionPlatform(item.optionKey)`）
- [x] `optionMetaMap` 从 overviewData 动态构建（含 name/description/platform）
- [x] `secOptionOptions` 从 overviewData 动态构建，fallback SEC_OPTIONS 14
- [x] 跨平台同名选项追加平台后缀消歧（`ASLR (elf)` / `ASLR (pe)`）

### 阶段 6：vite.config.ts 清理

- [x] 移除死代码变量
- [x] `loadEnv` 从顶层解构 import 改为单独 import（仍在使用，非移除）

### 阶段 7：验证

- [x] vue-tsc type-check 通过
- [x] pre-commit（Prettier + ESLint）通过
- [x] 本地联调：上传 mutilple.zip（ELF+PE+Mach-O），29 keys 全展示
- [x] 本地联调：Mach-O-only 扫描 → 7 项（scanned 过滤）
- [x] 本地联调：YES 绿/NO 红/N/A 灰高亮
- [x] 本地联调：覆盖率点击 → 单选项弹窗
- [x] 本地联调：跨平台 N/A 推导
- [x] 本地联调：legacy record 兼容
