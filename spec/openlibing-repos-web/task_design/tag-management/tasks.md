# 代码仓管理（openlibing-repos-web）Tag 管理 — 前端实现任务

> FE 需求名称：代码仓管理新增 Tag 管理能力

> 设计依据：同目录 `design.md`；需求提案：同目录 `proposal.md`；页面效果评审演示：同目录 `design-review.html`
> 实现范围：仅 `openlibing-repos-web`（宿主 `openlibing-web` 仅登记菜单/路由）；后端接口由 `openlibing-coderepo` 提供，本轮不改后端。
> 阶段划分：P0 路由与页签 → P1 数据层 → P2 Tag 页组件 → P3 公共组件增强 → P4 同步与权限 → P5 测试与质量闸门 → P6 交付前覆盖度比对

## P0 路由与页签

- [ ] 0.1 `src/router/index.ts` 新增子路由 `{ path: '/tag', name: 'reposTag', component: RepoIndex, meta: { title: '代码仓管理' } }`，与 `repos` / `reposBranch` 同组。
- [ ] 0.2 宿主 `openlibing-web` 路由/菜单登记 `reposTag`（`path: '/apps/repos/tag'`），参照 `reposBranch`；Tag 查询权限锚点 identification 以实测项 6 核对结果为准，禁止前端自行造码。
- [ ] 0.3 `src/views/repo/index.vue` 新增常量 `TAG_MANAGE_ROUTE_NAME = 'reposTag'` 与 `isTagRoute()`（`startsWith` 判定，参照 `isBranchRoute`）。
- [ ] 0.4 `activeTab` 扩展为三态：`route.name === REPO_MANAGE_ROUTE_NAME ? 'repo' : isTagRoute() ? 'tag' : 'branch'`。
- [ ] 0.5 `handleTabChange` 增加 `tag` 分支，调用 `navigateToTagManage()`；`el-tabs` 在分支管理页签后追加 `<el-tab-pane label="Tag 管理" name="tag" lazy>`。
- [ ] 0.6 页签内容使用 `v-show` 保状态：`<tags v-show="!showMetricsDetail && !showUtCoverageDetail && !showUtCoverageHistory && !showMetricsHistory" :key="tagPaneKey" v-model="tagSearchCache" :project="project" :initial-filter="tagInitialFilter" @filter-change="handleTagFilterChange" />`。
- [ ] 0.7 新增 `tagPaneKey` / `tagSearchCache` / `tagInitialFilter` / `handleTagFilterChange`，与分支页 `branchPaneKey` / `branchSearchCache` / `branchInitialFilter` / `handleBranchFilterChange` 一一对应。
- [ ] 0.8 URL 状态隔离：新增 `TAG_ONLY_QUERY_KEYS`（`tagPlatforms` / `tagRepoNameLike` / `tagNameLike` / `tagPlatformCreateBys` / `tagSortField` / `tagSortOrder` / `tagPageNum` / `tagPageSize`）与 `pickTagQuery` / `stripTagQuery`（与 `BRANCH_ONLY_QUERY_KEYS` / `pickBranchQuery` / `stripBranchQuery` 对称）；切换页签时互不清空、互不串键。
- [ ] 0.9 验证：`/apps/repos/tag` 可达；Tag ↔ 分支互切状态不丢失；刷新 / 深链恢复 `tag*` Query。

## P1 数据层（API 与类型）

- [ ] 1.1 `src/api/repo/url.ts` 新增常量（沿用 `CODE_REPO` 拼接风格）：`TAG_LIST = CODE_REPO + '/repo/tag/list'`、`TAG_FILTER_META = CODE_REPO + '/repo/tag/filter-meta'`、`SYNC_REPO_TAG = CODE_REPO + '/project-repo/sync-repo-tag'`。
- [ ] 1.2 重写 `src/api/repo/tag.ts`：移除 `queryRepoBranch({ branchType: '1' })` 误用；导出 `queryTagList` / `queryTagFilterMeta` / `syncRepoTag`，沿用 `api/repo/api.ts` 的 `RequestFunc` 泛型与错误处理风格。
- [ ] 1.3 定义 TS 类型（对齐后端 VO）：`TagInfo`（`id` 为 String）、`TagListParams`（`projectId` 为 number）、`PageResult<T>`、`FilterMetaOption`、`TagFilterMetaParams` / `TagFilterMetaResult`、`TagSyncStartResult` / `TagSyncProgressResult`。
- [ ] 1.4 解除 `TagManagement.vue` 对 `tag.ts` 旧接口的误用导入（组件本身保留、不接入），确认无编译残留。

## P2 Tag 页组件（`Tags.vue`）

- [ ] 2.1 新增 `src/views/repo/components/Tags.vue`，骨架对齐 `Branches.vue` 项目维度：工具栏（同步 Tag + 提示）、筛选工具栏（`CategorySearch` + 刷新 + 列配置）、表格、分页、空态。
- [ ] 2.2 props：`project`、`modelValue`、`initialFilter`；emits：`update:modelValue`、`filter-change`；页面初始化及分类编辑面板打开时复用单次聚合 filter-meta 请求。
- [ ] 2.3 表格列定义：平台 / 代码仓 / 名称 / Commit / 说明 / 创建人 / 创建时间；`row-key="id"`。
- [ ] 2.4 列渲染：平台 pill（空值 `--`）；代码仓链接（`dealRepoUrl` 去协议展示，新窗口 `repoUrl`）；名称链接（`tagUrl`）；Commit 等宽字体 SHA 前 7 位链接 `commitUrl`；后端跳过无法解析 Commit 的 Tag，故三项保持非空；所有 href 先经 `safeExternalUrl` 校验且只允许 `http:` / `https:`，非法时显示 `--` 且不生成链接；说明 `show-overflow-tooltip`；创建人 / 创建时间空值 `--`，时间 `formatTime`。
- [ ] 2.5 所有外链 `target="_blank" rel="noopener noreferrer"`。
- [ ] 2.6 排序：三列 `sortable="custom"` + `:sort-orders`（升序→降序→取消循环），文案 toast「代码仓/名称/创建时间已按升序/降序排列」；默认创建时间降序。
- [ ] 2.7 分页：`el-pagination`，默认 10，支持 10 / 20 / 50 / 100；分页 / 排序变化写 `tag*` Query 并从第 1 页重查（排序）或保留筛选（分页）。
- [ ] 2.8 空态：`Empty` 传 `:text="hasTagFilter ? '未找到符合条件的 Tag' : '暂无 Tag 数据'"`。
- [ ] 2.9 筛选 → 合并进 `tagSearchModel` → 写 URL（`replaceQuery`）→ 第 1 页重查；表头 `ColumnFilter` 打开平台/创建人面板时也触发对应维度 filter-meta，confirm/reset 走同一路径，保证候选数据和筛选状态与工具栏一致。
- [ ] 2.10 刷新：不使 filter-meta 缓存失效，仅重拉列表并保留筛选，toast「列表已刷新，当前筛选条件保持不变」。
- [ ] 2.11 请求竞态：`latestTagListRequestId` / `latestTagFilterMetaRequestId` 单调递增，丢弃过期响应；文本模糊输入 300ms 防抖。

## P3 公共组件增强（向后兼容）

- [ ] 3.1 `src/components/CategorySearch/CategorySearch.vue` 新增可选 emit `category-open`：在 `pendingCategory` 进入编辑态处携带 `field` 触发；既有使用方不监听则行为不变。
- [ ] 3.2 `Tags.vue` 监听 `category-open`：复用聚合 `filter-meta`（`filterMetaDimensions: ['platform', 'platformCreateBy']`），带 `latestTagFilterMetaRequestId` 防竞态，不按列拆分请求。
- [ ] 3.3 filter-meta 失败回退：先保留既有候选（上次成功加载的候选项）；无缓存时平台维度回退静态三平台选项（GitCode / Gitee / GitHub，无 count）、创建人维度空列表，单次失败仅提示一次，不阻塞页面。
- [ ] 3.4 `src/components/Empty.vue` 新增可选 `text` prop（默认「暂无相关内容！」），既有页面行为不变；Tag 页传两套空态文案。
- [ ] 3.5 回归：仓库列表、分支页等既有使用方无行为变化。

## P4 同步与权限

- [ ] 4.1 「同步 Tag」按钮：`el-tooltip` 提示「为保证数据一致性，代码托管平台新增、删除或修改 Tag 后，需同步至 openLiBing。系统支持手动同步；除手动同步外，Tag 随同步仓库定时任务一并核对同步。」，形态对齐分支页项目维度同步按钮。
- [ ] 4.2 点击校验写权限 → `syncRepoTag({ projectId })`；启动响应只读取 `taskId` 与可选 `total`，据此 toast「同步任务已提交[: N 个仓库]，后台执行中」→ 复用 `querySyncProgress` 轮询展示进度。
- [ ] 4.3 `successCount` / `failCount` / `failReasons` 只读取 `querySyncProgress` 终态：全成功「同步完成：N 个仓库全部成功」；部分成功「同步完成：成功 X 个 / 失败 Y 个」+ `failReasons` 列表；全失败「同步失败：共 N 个仓库，全部失败」+ 原因列表。
- [ ] 4.4 同步中按钮禁用（`syncTagLoading`）；离开页签停止轮询；重新进入通过 `querySyncProgress` 恢复进度态。
- [ ] 4.5 先完成后端实测项 6，确认 Tag 同步的 `menu_info.identification`；禁止依据相似命名猜测或新造权限码。
- [ ] 4.6 若核对结果为既有权限，直接复用对应常量；若后端确认是新锚点，再在 `src/constants/permissions-meta.ts` 登记映射。两种情况下未授权按钮均禁用并展示无权限提示（复用 `NoPermissionPopover` 或等价交互）。
- [ ] 4.7 核验「同步仓库」「同步分支」「同步 Tag」分别使用独立 loading；任一按钮运行时不得禁用另外两个按钮。
- [ ] 4.8 独立 Tag 接口返回“当前项目 Tag 同步正在执行”时仅结束 Tag 按钮 loading 并提示，不启动重复轮询、不改变仓库同步按钮状态。

## P5 测试与质量闸门

- [ ] 5.1 组件 / 工具单测：URL Query 隔离（`pickTagQuery` / `stripTagQuery`）、排序三态循环、空态切换、filter-meta 竞态丢弃过期响应。
- [ ] 5.2 手工回归：三平台列表展示、组合筛选、排序、分页、外链跳转、同步三终态、空态两文案、详情返回状态保留、Tag ↔ 分支互切。
- [ ] 5.3 构建：子应用 `pnpm build` 通过；`TagManagement.vue` 孤儿组件与旧 `tag.ts` 导入清理无编译告警。
- [ ] 5.4 `pre-commit` 对全部变更文件运行至 Passed；按 TypeScript / JavaScript `coding-standards` 自检。
- [ ] 5.5 多轮本地预检视至末轮零新增意见（`gitcode-pr-review` 本地预检视模式）。
- [ ] 5.6 权限用例：未授权账号的同步按钮禁用并有明确提示；绕过前端直接调用 Tag 列表/同步接口时，后端仍拒绝未授权请求。

## P6 交付前覆盖度比对

- [ ] 6.1 逐条比对 `proposal.md`、`design.md`、`design-review.html`、`tasks.md`，输出「设计点｜来源文档｜是否覆盖｜实现证据｜未覆盖原因」。
- [ ] 6.2 与后端对齐 `design.md` 第 10 章待实测项（权限锚点、同步进度契约、filter-meta count 口径、网关前缀与超时），结论回填本目录 SPEC。
- [ ] 6.3 如实现偏离方案，先更新全部受影响 SPEC 并重新串讲确认，再交用户自测。

## P7 Tag 管理体验修复（本轮实施计划）

- [ ] 7.1 先补失败测试：断言 `App.vue` 包含 `/tag` ↔ `/apps/repos/tag` 映射，刷新后 `reposTag` 与 `tag*` Query 均可恢复。
- [ ] 7.2 最小实现宿主/子应用 Tag 路由双向映射，运行定向测试确认通过。
- [ ] 7.3 先补失败测试：平台表头存在 `ColumnFilter`，并与顶部 `CategorySearch` 共享 `platformsFilter`。
- [ ] 7.4 最小实现平台表头筛选；确认/重置复用 `onTagColumnFilterChange`，不新增平行状态。
- [ ] 7.5 将元数据测试从“两次单维请求”改为“一次双维请求”，覆盖初始化、刷新、筛选变化、迟到响应和失败保留缓存。
- [ ] 7.6 将 `loadTagMeta(dimension)` 收敛为一次 `fetchTagFilterMeta()`：请求固定携带 `['platform', 'platformCreateBy']`，一次响应原子更新两个维度，单 request id 防竞态。
- [ ] 7.7 先补失败测试：HTTPS、SSH、`.git` 后缀仓库地址展示 `owner/repo`；异常 URL 回退 `repoName`；空值展示 `--`。
- [ ] 7.8 在 `Tags.vue` 复用 `dealRepoUrl(repoUrl)` 生成展示文本，链接仍使用服务端 `repoUrl`。
- [ ] 7.9 先补失败测试：说明列使用专用 Tooltip；内容容器具备定宽、限高、换行和纵向滚动样式，空说明不创建 Tooltip。
- [ ] 7.10 最小实现说明 Tooltip，覆盖普通文本、多行文本、无空格超长签名和空值。
- [ ] 7.11 运行 `pnpm vitest run tests/unit/TagsSyncProgress.test.ts` 及新增路由/展示测试，再运行受影响测试集与构建。
- [ ] 7.12 对本轮变更文件执行 pre-commit、增量覆盖率测量、TypeScript/JavaScript 编码规范自检和本地预检视，末轮新增意见数必须为 0。
- [ ] 7.13 按 `self-test.md` 在本地多服务环境验证独立地址、平台筛选、单次元数据请求、仓库展示与说明 Tooltip，并留截图/网络请求证据。
