# design：SCA 风险数据看板列配置与导出筛选条件透传改造

- 仓：openlibing-web（`apps/web-openlibing`）
- 日期：2026-11-24
- 关联：proposal.md

## 一、现状与代码锚点

| 项                       | 位置                                                                                              | 说明                                                                                                                                                |
| ------------------------ | ------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| 页面组件                 | `src/views/sca/softInformation/communityList.vue`                                                 | Options API 单文件组件，含 `openSourceCompliance` / `projectCompliance` 两个 tab                                                                    |
| 开源片段引用合规列定义   | 同上 `data().table.column`                                                                        | repository / platform / scanTime / scanResult(含筛选) / branch / riskFileNum                                                                        |
| 项目合规列定义           | 同上 `data().table.projectColumn`                                                                 | repository / platform / scanTime / scanResult(name=repoResult，含筛选) / branch / commitId / fileNum                                                |
| 表头筛选机制             | `filterDropdown` 组件 + `handleTableFilter`                                                       | 筛选值收集到 `tableFilters`；列表查询目前仅透传 `scanResult`（开源 tab）/ `repoResult`（项目 tab）                                                  |
| 列表查询                 | `initQueryData()`                                                                                 | 开源 tab → `getRepos`（GET `/gateway/openlibing-sca/open/scan/repos`）；项目 tab → `getProjectRepos`（GET `/gateway/openlibing-sca/license/repos`） |
| 页面级筛选               | props：`chooseCommunityValue` / `choosePlatformValue` / `chooseGitUrlValue` / `chooseBranchValue` | 变更时 `resetQueryContext()` + `initQueryData()`                                                                                                    |
| 排序                     | `sortParams`（sortColumn/sortOrder）                                                              | `handleCustomSort`                                                                                                                                  |
| 开源 tab 导出            | `exportExcel()`                                                                                   | POST `/gateway/openlibing-sca/open/scan/export/community/count`，参数仅 community/platform/projectId                                                |
| 项目合规导出             | `exportLicenseExcel()` / `exportUnconfirmedExcel()` + `handleExportCommand`                       | POST `license/export/community`、GET `license/export/unconfirmed`，参数仅 community/platform                                                        |
| 列配置公共组件           | `src/components/TableColumnSetting.vue`                                                           | 代码仓管理列表已在用                                                                                                                                |
| 选项来源（录入仓库弹窗） | `src/views/Repos/index.vue`                                                                       | `openSourceMap`（lead=主导开源、participate=参与开源）、`purposeList`（9 项用途）                                                                   |

## 二、方案设计

### 2.1 列配置改造（开源片段引用合规 tab）

1. **引入页面专用列配置组件**（2026-11-24 二轮修订）：
   - **不改动公共 `TableColumnSetting.vue`**（避免影响其他模块），新建页面专用组件
     `src/views/sca/component/CommunityColumnSetting.vue`，仅在 communityList 注册使用。
   - 样式严格遵循设计稿（figma node 83-1357）：
     - 触发按钮：text 文字按钮「列配置」，setting 图标 16×16，图标-文字间距 4px，文字 #191919 14px Regular
     - 弹层：560px 宽（470 加宽以容纳长字段单行）、白底、边框 #E5E7EB、圆角 4px；padding 顶 36px / 左右 38px / 底 23px
     - 标题「请选择表格列」16px Medium #191919，标题距勾选网格 40px
     - 勾选网格 3 列 grid、行距 14px、列距 8px；复选框 14×14 圆角 2px，label 14px Medium #191919
     - 复选框配色：选中/全选 #006BE6；未选中 border #DCDFE6；禁用 bg #F5F7FA / border #E4E7ED / 文字 #C9C9C9 / 勾 #A9ABAD
     - 分割线 1px #DBDBDB（距网格 20px、距 footer 12px）；footer 左「全选」，右侧按钮组 gap 8px：
       「确定」（主）+「恢复默认」（次），按钮 80×32 圆角 4px padding 0 16px，字号 14px 字重 600；
       主按钮四态：默认 #006BE6 / 悬浮 #4E99EF / 点击 #0062D1 / 禁用 #99C4F5（白字）；
       次按钮四态：默认 白底+边框 #E5E7EB+文字 #575D6C / 悬浮 bg #F1F7FE+边框 #BED8F9+文字 #026CE6 /
       点击 bg #F1F7FE+边框 #026CE6 / 禁用 白底+边框与文字 50% 透明度
       （figma node 84-608 按钮四态规格）
   - 组件为受控展示层（props: modelValue/groups/checkedProps/checkAll/indeterminate，
     emits: update:modelValue/checked-change/check-all-change/confirm/reset/before-enter），
     勾选临时态、持久化仍由 `useTableColumnSetting` composable（pageStorageId
     `sca-community-opensource`）持有；composable 未导出勾选集合，由 `visibleColumns` 派生
     `columnSettingCheckedProps`。
   - **配置项分组结构**（适配待处理/已处理告警数二级表头，共 15 项）：
     - 基础列（无分组标题）：代码仓、代码平台、最新扫描时间、任务状态、分支、告警总数、开源类型、用途
     - 「待处理告警数」分组：总数、License引用风险、Copyright风险、License&Copyright风险
     - 「已处理告警数」分组：总数、人工分析数量、自动分析数量
   - `OPENSOURCE_ALL_COLUMNS` = 主列（8）+ 分组子列（7）；子列仅存在于列配置模型，
     表格渲染仍由既有嵌套 `el-table-column` 承载，各子列以 `isColumnVisible(prop)` 控制 `v-if`；
     分组父表头在任一子列可见时展示（`unConfirmedGroupVisible` / `confirmedGroupVisible`）。
2. **列模型扩展**：
   - `table.column` 中每列补充 `visible` 属性；存量列全部 `visible: true`，且**不改变**任何存量列的 label/id/prop/sortable/filters 定义与渲染分支。
   - 新增两列定义（`visible: false`，默认隐藏）：
     - `{ label: '开源类型', id: 'openSource', visible: false, filterAble: true, newFilterIcon: true, filters: [{label:'主导开源', value:'lead'}, {label:'参与开源', value:'participate'}] }`
     - `{ label: '用途', id: 'purpose', visible: false, filterAble: true, newFilterIcon: true, filters: [{label:'工程&配置文件', value:'工程&配置文件'}, {label:'文档', value:'文档'}, {label:'构建', value:'构建'}, {label:'测试', value:'测试'}, {label:'自研工具（不参与构建）', value:'自研工具（不参与构建）'}, {label:'自研工具（参与构建）', value:'自研工具（参与构建）'}, {label:'自研源码', value:'自研源码'}, {label:'运维部署', value:'运维部署'}, {label:'预研&技术', value:'预研&技术'}] }`
   - 选项值**硬约束**：必须与 `Repos/index.vue` 的 `openSourceMap`/`purposeList` 完全一致，不新增、不遗漏。为防止两处漂移，实现时可将选项常量抽取为共享常量模块（如 `src/constants/` 下新增或复用既有常量文件），Repos 与 communityList 共同引用；若评审认为改动面过大，允许先在 communityList 内按上表字面量对齐实现。
   - 模板层：列渲染循环增加 `v-if="column.visible !== false"`（存量列无 visible 字段时视为展示，保证向后兼容）；新增列单元格展示后端返回的文本值（开源类型按枚举映射中文，用途直接展示文本），空值展示 `--`。
3. **筛选透传**：
   - `handleTableFilter` 已按 `name` 收集筛选值到 `tableFilters`；新增列 `name` 分别取 `openSource` / `purpose`。
   - `initQueryData()` 开源 tab 分支：在现有 `scanResult` 透传逻辑同位置，增加 `openSource` / `purpose` 筛选数组透传（联调已确认后端参数为**单数 `openSource` / `purpose`，多选值逗号拼接**，commit bc96409 联调记录）。
   - `resetTableFilters()` / `filterResetKey` 机制无需改动，天然覆盖新增列。
4. **列配置状态持久化**：复用 composable 内建持久化机制（`useTableColumnSetting` 的 `pageStorageId: 'sca-community-opensource'`），localStorage key 遵循代码库统一约定 `mytable_column_sca-community-opensource_{userId}`；默认值 = 存量列全展示 + 新增两列隐藏。
5. **必要列锁定（2026-11-25 三轮修订）**：代码仓/代码平台/分支三列标记 `columnSettingDisabled: true`（一行 = 平台+代码仓+分支扫描结果，三列共同构成行唯一标识），列配置面板中禁用取消勾选、强制保持勾选；全选框与半选计算仅统计非锁定列（composable `syncCheckAllState` 已排除 disabled），全不选时锁定列自动保留；持久化兜底由 `normalizeVisibleProps` 强制恢复锁定列。禁用态样式沿用设计稿规格（bg #F5F7FA / border #E4E7ED / 文字 #C9C9C9 / 勾 #A9ABAD），`CommunityColumnSetting` 已内建支持。

### 2.2 开源片段引用合规导出改造

1. **按钮改下拉**：复用项目合规 tab 已有的 `el-dropdown` + `el-button` + `QuestionFilled` tooltip 模式（`communityList.vue` 模板 37-86 行），将开源 tab 的单一导出按钮改为：
   - `导出当前列表`（command: `exportCommunityCurrent`）— tooltip：导出符合当前筛选条件的数据
   - `导出待处理`（command: `exportCommunityPending`）— tooltip：导出待处理（未处理告警）数据
   - 下拉样式与项目合规导出下拉保持一致（`dropdown-item-content` / `dropdown-tip` 既有样式类）。
2. **筛选条件透传**：新增 `buildExportBaseParams()` / `buildCommunityExportParams()` 方法，统一组装当前页面所有筛选条件：
   - 页面级：`community` / `platform` / `repository`（chooseGitUrlValue）/ `branch`
   - 表头筛选：`scanResult`（join ','）、`openSource`、`purpose`（数组）
   - 排序：`sortColumn` / `sortOrder`
   - `projectId`（沿用现状）
   - `exportExcel` 改为「导出当前列表」实现并接入上述参数；「导出待处理」在筛选条件基础上追加 `pendingRiskOnly: true`（联调已确认口径参数，原占位 `unConfirmed` 已废弃）。
   - loading 状态、错误提示沿用现有 `exportLoading` / `exportActiveParams` 模式。
3. **文件格式**：不动导出接口返回的文件类型与字段口径（保持 `.xls`/现有规范，以后端实际为准）。

### 2.3 项目合规导出改造

1. `exportLicenseExcel` / `exportUnconfirmedExcel` 的 params 从仅 community/platform 升级为：
   - 页面级：`community` / `platform` / `repository` / `branch`
   - 表头筛选：`repoResult`
   - 排序：`sortColumn` / `sortOrder`（如接口支持）
2. 复用 2.2 的 `buildExportParams(extra)`，避免重复拼参逻辑。
3. 文件格式、字段范围完全不变。

## 三、影响范围

| 层           | 文件                                              | 变更                                                                                                             |
| ------------ | ------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| 前端         | `src/views/sca/softInformation/communityList.vue` | 列配置引入、新增两列与筛选、导出下拉改造、导出参数透传                                                           |
| 前端（可选） | `src/constants/*` 或新常量文件                    | openSource/purpose 选项常量抽取共享（评审决定）                                                                  |
| 前端         | `src/api/scaApi/softWareCompent.js`               | 仅当导出接口新增/调整参数封装时补充注释级说明，接口路径不变                                                      |
| 后端         | openlibing-sca 相关服务                           | 列表接口返回 openSource/purpose 字段、筛选参数支持；导出接口筛选参数与「待处理」口径支持（跨团队依赖，需提需求） |

**明确不改**：存量列渲染逻辑、`filterDropdown` 组件本身、TableColumnSetting 组件本身、项目合规列定义、导出文件格式。

## 四、验证方式

- 手工验证：对照 proposal 验收清单逐条走查（两个 tab、列配置显隐、筛选组合、导出内容与筛选一致性、无筛选全量导出、loading 与错误分支）。
- 单元测试（如有行为变化且可测）：`buildExportParams` 参数拼装、新增列 visible 默认值、筛选值收集可抽函数补充最小测试；若组件级测试成本过高，在任务说明中注明原因。
- 回归点：任务状态筛选、时间排序、分页、代码仓/告警数跳转、项目合规导出两分支在无筛选时的行为与改造前一致。

## 五、风险与依赖

| 风险/依赖        | 说明                                                                                            | 缓解                                                                                                                            |
| ---------------- | ----------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| 后端接口能力     | 列表/导出接口需支持 openSource/purpose 字段返回与筛选、待处理导出口径                           | 提前与后端对齐参数契约（开放问题 1-4），前端可按契约先行联调                                                                    |
| 选项漂移         | communityList 与 Repos 两处选项定义可能不一致                                                   | 抽共享常量（推荐）或字面量对齐 + 验收项 4 走查                                                                                  |
| 列配置持久化兼容 | localStorage key 与既有其他页面 key 冲突                                                        | 统一遵循 composable 命名约定：`mytable_column_sca-community-opensource_{userId}`（`pageStorageId: 'sca-community-opensource'`） |
| 导出下拉交互回归 | 开源 tab 导出按钮从 button 变 dropdown，需确认 `canHandle('community_export')` 权限判断不受影响 | 保持权限包裹位置不变                                                                                                            |
