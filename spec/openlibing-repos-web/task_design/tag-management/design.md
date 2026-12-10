# 代码仓管理（openlibing-repos-web）Tag 管理 — 设计

> FE 需求名称：代码仓管理新增 Tag 管理能力

> 前端设计文档，对应后端 `openlibing-coderepo` 的 [tag-management 设计](../../../openlibing-coderepo/task_design/tag-management/design.md)，以及页面效果原型 `design-review.html`（目标态布局、筛选交互、文案、列配置均以原型「页面效果演示」模式为准）。
>
> - 承载仓库：`openlibing-repos-web`（代码仓管理子应用）
> - 交付物：Tag 管理页签（项目管理维度）列表 / 筛选 / 排序 / 分页 / 手动同步
> - 关联文件：
>   - `src/views/repo/index.vue`（页签与路由收敛，参照分支管理 tab 实现）
>   - `src/views/repo/components/Tags.vue`（新增，参照 `Branches.vue`）
>   - `src/api/repo/tag.ts`（重写）、`src/api/repo/url.ts`（新增常量）
>   - `src/router/index.ts`（新增 `reposTag` 子路由）
>   - 宿主 `openlibing-web`：菜单/路由登记 `reposTag`（参照 `reposBranch`）

---

## 1. 方案设计

### 1.1 背景

- 后端已完成 `openlibing-coderepo` 的 Tag 数据模型（`Tag` / `RepoTag`）与三接口能力：列表、筛选元数据、手动同步，并决定本轮**只做项目管理维度**的 Tag 管理（列表/筛选/同步/分页），不做 per-repo Tag 标签页、不做分支管理页的 Tag 对比与迁出。
- 前端现状：
  - `src/views/repo/components/TagManagement.vue` 是迁移遗留的 per-repo「新建 Tag」弹窗，内部误用 `queryRepoBranch({ branchType: '1' })` 分支接口取数据，**未被任何页面引用（孤儿组件）**，与后端新模型不匹配。
  - 项目管理维度的分支管理页 `Branches.vue` 已沉淀了完整的「筛选工具栏（CategorySearch + 刷新 + 列配置）+ 表头列筛选（ColumnFilter）+ 排序 + 分页 + 空态 + URL 状态隔离」范式，Tag 管理页应完全对齐该范式，保持两个项目管理维度页面行为一致。
- 后端交付边界（引述）：Tag 管理页签与独立组件「本轮不实现，进入后续版本」，由前端按后端接口契约自行落地；后端同步能力支持「独立写权限」校验与「手动同步 + 定时同步（每天 12:00 与 00:00）」双通道。

### 1.2 目标

1. 在代码仓管理页新增「Tag 管理」页签，提供项目管理维度的 Tag 列表、筛选、排序、分页。
2. 支持「同步 Tag」手动同步入口，复用现有同步进度反馈能力，并展示同步结果摘要（全成功 / 部分成功 / 全部失败 + 失败原因）。
3. 筛选状态写入独立 URL Query，与现有 `branchFilter` 隔离，支持刷新 / 分享 / 返回保留。
4. 复用 `Branches.vue` 的筛选交互与空态范式，保持「分支管理」「Tag 管理」两个项目管理维度页面交互一致。

### 1.3 非目标（本轮不实现）

- 不做 per-repo Tag 标签页（`TagManagement.vue` 遗留弹窗不改造、不接入；其行为与后端新模型不一致，后续单独决策）。
- 不做分支管理页的 Tag 对比与迁出。
- 不做 Tag 的创建 / 删除 / 编辑（仅浏览 + 同步）。
- 不做定时同步的前端侧触发（定时同步由后端执行，前端仅展示结果）。
- 不改动共享组件 `CategorySearch`、`ColumnFilter` 的既有对外行为（只允许向后兼容的增强，见 2.4）。

### 1.4 关键结论

| 项         | 结论                                                                                                   |
| ---------- | ------------------------------------------------------------------------------------------------------ |
| 新增组件   | `src/views/repo/components/Tags.vue`（项目管理维度），不修改 `TagManagement.vue`                       |
| 路由       | 子应用新增 `{ path: '/tag', name: 'reposTag' }`；宿主登记 `reposTag` 菜单路由                          |
| 页签       | `index.vue` 的 `el-tabs` 增加 `name="tag"` 页签「Tag 管理」，`activeTab`/`handleTabChange` 扩展        |
| 筛选状态   | 独立 URL Query 前缀 `tag*`，与 `branchFilter` 完全隔离                                                 |
| 列表接口   | `POST /repo/tag/list`（后端 6.1）                                                                      |
| 筛选元数据 | `POST /repo/tag/filter-meta`，平台与创建人维度单次聚合请求                                             |
| 同步接口   | `POST /project-repo/sync-repo-tag`，返回 `taskId`（可选 `total`），终态统计经 `querySyncProgress` 获取 |
| 同步权限   | 绑定后端登记的写权限锚点，具体 `menu_info.identification` 待后端实测项 6 核对（见 2.7、第 10 章）      |
| 空态文案   | 无筛选条件「暂无 Tag 数据」；有筛选条件「未找到符合条件的 Tag」                                        |
| 默认排序   | 创建时间降序（`platformCreateTime DESC`）                                                              |

---

## 2. 实现逻辑设计

### 2.1 目标架构

```
openlibing-web（宿主）                     openlibing-repos-web（子应用）
┌───────────────────────┐                ┌──────────────────────────────────────┐
│ 菜单/路由 reposTag    │ ─── micro-app ─▶│ router: {path:'/tag', name:'reposTag'} │
│ （参照 reposBranch）   │                │            │                         │
└───────────────────────┘                │            ▼                         │
                                        │ views/repo/index.vue                  │
                                        │  el-tabs: 仓库管理/分支管理/Tag 管理    │
                                        │           │ (name="tag")              │
                                        │           ▼                           │
                                        │ components/Tags.vue  ──▶ api/repo/tag.ts
                                        │   工具栏 + 表格 + 分页    ──▶ url.ts 常量
                                        └──────────────────────────────────────┘
```

关键原则：

- **页签收敛在 `index.vue`**：新增页签与分支管理页签结构一致（`el-tab-pane name="tag" lazy`），Tag 页内部状态通过 `v-show` 保留（对齐分支页 `v-show` 注释的取舍：从「代码度量/UT 覆盖率详情」返回时不丢失筛选/分页状态）。
- **组件独立**：`Tags.vue` 独立承载 Tag 页全部逻辑，不在 `Branches.vue` 中堆叠。
- **URL 状态独立**：`tag*` 前缀 Query，避免与 `branchFilter` 的 `platforms/repoUrlLike/...` 键冲突。

### 2.2 路由与页签改造

#### 2.2.1 子应用路由（`src/router/index.ts`）

在现有 `repos`、`reposBranch` 之后追加：

```ts
{
  path: '/tag',
  name: 'reposTag',
  component: RepoIndex,
  meta: { title: '代码仓管理' }
}
```

#### 2.2.2 宿主路由/菜单（`openlibing-web`）

- 路由配置新增 `reposTag`（`path: '/apps/repos/tag'`，name `reposTag`），与 `reposBranch` 同组。
- 菜单权限登记：`menu_url_info` 中为 `reposTag` 登记 Tag 查询权限锚点（identification 待实测项 6 核对，禁止前端自行造码）。

#### 2.2.3 `index.vue` 页签逻辑

新增常量与工具函数（对齐现有 `REPO_MANAGE_ROUTE_NAME` / `isBranchRoute` / `branchTabRouteCache` 模式）：

```ts
// 路由名
const TAG_MANAGE_ROUTE_NAME = 'reposTag';
// 是否 Tag 管理路由（含详情子路由判断，参照 isBranchRoute 的 startsWith 判定）
function isTagRoute(): boolean { ... }

// activeTab：repo | branch | tag
const activeTab = computed(() =>
  route.name === REPO_MANAGE_ROUTE_NAME ? 'repo' : isTagRoute() ? 'tag' : 'branch'
);

function handleTabChange(tab: string): void {
  if (tab === 'repo') { /* 现有逻辑 */ }
  else if (tab === 'tag') { navigateToTagManage(); }
  else { navigateToBranchManage(); }
}
```

页签模板（在「分支管理」页签之后）：

```html
<el-tab-pane label="Tag 管理" name="tag" lazy>
  <div class="repo-container">
    <!-- 使用 v-show 而非 v-if：与分支页一致，进入代码度量/UT 覆盖率详情返回后保留筛选/分页状态 -->
    <tags
      v-show="!showMetricsDetail && !showUtCoverageDetail && !showUtCoverageHistory && !showMetricsHistory"
      :key="tagPaneKey"
      v-model="tagSearchCache"
      :project="project"
      :initial-filter="tagInitialFilter"
      @filter-change="handleTagFilterChange"
    />
  </div>
</el-tab-pane>
```

- `tagPaneKey`：进入详情再返回时自增刷新，对齐 `branchPaneKey`。
- `tagSearchCache` / `tagInitialFilter` / `handleTagFilterChange`：与分支页的 `branchSearchCache` / `branchInitialFilter` / `handleBranchFilterChange` 一一对应。

#### 2.2.4 URL 状态隔离（重点）

分支页现有机制：`BRANCH_ONLY_QUERY_KEYS` + `pickBranchQuery` / `stripBranchQuery`，在切换页签时仅保留各自 Query。

Tag 页新增独立键（统一 `tag` 前缀，避免与分支 `platforms`、`repoUrlLike`、`branchNameLike` 等键冲突）：

| Query 键                     | 含义                                 | 对应后端参数           |
| ---------------------------- | ------------------------------------ | ---------------------- |
| `tagPlatforms`               | 代码托管平台（数组，URL 内逗号分隔） | `platforms`            |
| `tagRepoNameLike`            | 代码仓模糊                           | `repoNameLike`         |
| `tagNameLike`                | Tag 名称模糊                         | `tagNameLike`          |
| `tagPlatformCreateBys`       | 创建人（数组）                       | `platformCreateBys`    |
| `tagSortField`               | 排序列                               | `sortField`            |
| `tagSortOrder`               | 排序方向                             | `sortOrder`            |
| `tagPageNum` / `tagPageSize` | 分页                                 | `pageNum` / `pageSize` |

- `TAG_ONLY_QUERY_KEYS` 只含上述 `tag*` 键；`stripTagQuery` / `pickTagQuery` 实现与分支页对称。
- 切换页签时 `branchFilter` 与 `tagFilter` 互不清空，且互不混用键。

### 2.3 页面结构（`Tags.vue`）

对齐 `Branches.vue` 项目维度骨架：

```
┌────────────────────────────────────────────────────────────────┐
│ 代码仓管理  ▍仓库管理 ▍分支管理 ▍Tag 管理（当前）      [面包屑/返回]│
├────────────────────────────────────────────────────────────────┤
│ [同步 Tag]（主按钮，含帮助文案 hover 提示）                       │
├────────────────────────────────────────────────────────────────┤
│ [点击添加筛选条件 ▾]   （CategorySearch，含已选条件 token）        │
│ [刷新]  [列配置]                                                │
├────────────────────────────────────────────────────────────────┤
│ 代码托管平台 │ 代码仓 │ 名称 │ Commit │ 说明 │ 创建人 │ 创建时间  │
│ （列筛选+排序见 2.5）                                            │
├────────────────────────────────────────────────────────────────┤
│ 空态：暂无 Tag 数据 / 未找到符合条件的 Tag                        │
├────────────────────────────────────────────────────────────────┤
│ 分页：共 N 条 / 10 条/页 / 页码                                  │
└────────────────────────────────────────────────────────────────┘
```

- 筛选条与表格的交互全部复用 `Branches.vue` 已验证的组件组合：`CategorySearch`（工具栏）+ `ColumnFilter`（表头列筛选）+ `列配置`（列显隐）+ `Empty`（空态）。
- 「同步 Tag」按钮形态与分支页项目维度同步按钮一致：带 hover 提示文案「为保证数据一致性，代码托管平台新增、删除或修改 Tag 后，需同步至 openLiBing。系统支持手动同步；除手动同步外，每天 12:00 和 00:00 定时同步所有项目仓库的 Tag。」

### 2.4 筛选模型与聚合加载

#### 2.4.1 筛选字段（CategorySearch 维度）

| 维度 key   | 分组     | 编辑器类型                   | 后端字段            |
| ---------- | -------- | ---------------------------- | ------------------- |
| `platform` | 仓库信息 | checkbox（候选项带 count）   | `platforms`         |
| `repo`     | 仓库信息 | 文本模糊（「支持模糊匹配」） | `repoNameLike`      |
| `tag`      | Tag 信息 | 文本模糊                     | `tagNameLike`       |
| `creator`  | Tag 信息 | checkbox（候选项带 count）   | `platformCreateBys` |

#### 2.4.2 filter-meta 单次聚合请求

对齐分支页 `Branches.vue`：页面挂载、刷新、筛选变化或候选编辑器打开时，每轮只发一次 `POST /repo/tag/filter-meta`，body 固定携带 `filterMetaDimensions: ['platform', 'platformCreateBy']`。

- 「代码托管平台」和「创建人」共用同一响应、缓存与竞态控制，禁止按列拆成多个请求。
- 表头 `ColumnFilter` 与 `CategorySearch` 共用 `platformsFilter` / `platformCreateBysFilter`，确认或重置后走相同刷新路径。
- `latestTagFilterMetaRequestId` 单调递增，仅应用最新响应；一次响应原子更新两个维度。
- 失败时保留既有候选；平台无缓存时回退静态三平台，创建人无缓存时展示空列表；单次失败仅提示一次。
- 筛选条件变化后重新聚合 count，保证当前组合条件下的候选数量准确。

#### 2.4.3 筛选触发与刷新

- CategorySearch `change` → 合并进 `tagSearchModel` → 写 URL Query（`replaceQuery`，不触发路由跳转刷新）→ 从第 1 页重新拉列表。
- 表头 `ColumnFilter` confirm/reset → 同一路径，保证工具栏与列筛选状态一致（对齐分支页 `onBranchFilterChange`）。
- 点「刷新」：重新拉列表，并以一次聚合请求刷新全部 filter-meta，保留筛选（toast「列表已刷新，当前筛选条件保持不变」）。

### 2.5 列表、排序与分页

#### 2.5.1 列表请求

```ts
POST / repo / tag / list;
{
  (projectId,
    platforms,
    repoNameLike,
    tagNameLike,
    platformCreateBys,
    pageNum,
    pageSize,
    sortField,
    sortOrder);
}
```

- `projectId` 取 `project.value?.projectId`（对齐现有页面取法）。
- 无任何筛选且无数据 → 空态「暂无 Tag 数据」；有筛选且无匹配 → 空态「未找到符合条件的 Tag」。
- 首屏：`tagInitialFilter` 非空时直接携带筛选查询（刷新/分享 URL 直达）。

#### 2.5.2 排序

| 排序列   | `sortField`          | 默认方向 | 点击文案 toast                |
| -------- | -------------------- | -------- | ----------------------------- |
| 代码仓   | `repoName`           | 升序     | 「代码仓已按升序/降序排列」   |
| 名称     | `tagName`            | 升序     | 「名称已按升序/降序排列」     |
| 创建时间 | `platformCreateTime` | 降序     | 「创建时间已按升序/降序排列」 |

- 表头 `sortable="custom"` + `:sort-orders`（对齐分支页 `branchSortOrders`，统一「升序→降序→取消」循环）。
- 排序变化写 `tagSortField` / `tagSortOrder` 到 URL，从第 1 页重新查询。

#### 2.5.3 分页

- `el-pagination`，`pageNum` / `pageSize` 写 `tagPageNum` / `tagPageSize` URL 键；`page-size` 默认 10，支持 10/20/50/100。
- 分页变化不重置筛选。

#### 2.5.4 表格列定义

| 列           | prop                 | 宽  | 筛选                                                         | 排序   | 渲染                                                      |
| ------------ | -------------------- | --- | ------------------------------------------------------------ | ------ | --------------------------------------------------------- |
| 代码托管平台 | `platform`           | 160 | ColumnFilter（checkbox，options 来自 filter-meta，带 count） | -      | 平台 pill（`branch-platform-pill` 样式，空值 `--`）       |
| 代码仓       | `repoName`           | 300 | ColumnFilter（文本模糊）                                     | custom | 链接：新窗口打开 `repoUrl`（`dealRepoUrl` 去协议展示）    |
| 名称         | `tagName`            | 200 | ColumnFilter（文本模糊）                                     | custom | 链接：新窗口打开 `tagUrl`                                 |
| Commit       | `commitSha`          | 170 | -                                                            | -      | 等宽字体短 SHA（前 7 位），链接到 `commitUrl`，新窗口打开 |
| 说明         | `tagMessage`         | 200 | -                                                            | -      | `show-overflow-tooltip`（悬浮显示全量，空值 `--`）        |
| 创建人       | `platformCreateBy`   | 120 | ColumnFilter（checkbox，options 来自 filter-meta，带 count） | -      | 空值 `--`                                                 |
| 创建时间     | `platformCreateTime` | 200 | -                                                            | custom | `formatTime` 格式化，空值 `--`                            |

- 列显隐：列配置面板（对齐分支页 `列配置`），受 `visibleColumns` 控制，`平台/代码仓/名称` 为固定列（`fixed="left"`）。
- 行点击/链接均为 `target="_blank" rel="noopener noreferrer"`（安全要求见第 7 章）。
- `repoUrl` / `tagUrl` / `commitUrl` 作为 href 前必须通过 `safeExternalUrl` 的 `http:` / `https:` 白名单校验；`dealRepoUrl` 只用于生成展示文本，不能替代链接校验。

### 2.6 手动同步

#### 2.6.1 交互流程

1. 点击「同步 Tag」→ 校验写权限（见 2.7）→ `POST /project-repo/sync-repo-tag`（body 仅 `{ projectId }`）。
2. 启动接口立即返回 `{ taskId, total? }`；`total` 尚未完成任务初始化时可省略：
   - **发起成功**：有 `total` 时 toast「同步任务已提交：N 个仓库，后台执行中」，无 `total` 时 toast「同步任务已提交，后台执行中」；随后复用现有同步进度反馈（`querySyncProgress` 轮询 + 进度 popover，与仓库列表页同步进度展示一致）。
   - `successCount`、`failCount`、`failReasons` 只从 `querySyncProgress` 的终态响应读取，启动接口不返回尚未产生的终态统计。
   - **全部成功**：进度完成态展示「同步完成：N 个仓库全部成功」。
   - **部分成功**：展示「同步完成：成功 X 个 / 失败 Y 个」，失败原因列表（`failReasons`）逐条展示（仓库名 + 原因）。
   - **全部失败**：展示「同步失败：共 N 个仓库，全部失败」，原因列表逐条展示。
3. 同步过程中按钮禁用（`syncTagLoading`）；页面 tab 切换、刷新时若任务仍在执行，进入页面后通过 `querySyncProgress` 恢复进度态。

#### 2.6.2 与现有同步能力复用

- 进度查询：复用仓库列表页的同步进度查询接口 `querySyncProgress`（`api/repo/api.ts` 已有导出）。
- 摘要展示：新增轻量结果 popover/MessageBox（对齐仓库页同步进度 popover 结构），不新增全局弹窗组件。

### 2.7 权限处理

| 场景                                       | 权限                               | 处理                                                                                        |
| ------------------------------------------ | ---------------------------------- | ------------------------------------------------------------------------------------------- |
| 页面访问（Tag 管理 tab / `reposTag` 路由） | 菜单权限（宿主菜单控制路由可见性） | 无权限则菜单不展示、路由不可达（宿主既有机制）                                              |
| 「同步 Tag」按钮                           | 后端登记的**独立写权限锚点**       | 未授权时按钮禁用 + hover 展示无权限提示（复用 `NoPermissionPopover` 或等价的禁用+提示交互） |

> ⚠️ 实测依赖：后端实测项 6 —— 「现有权限菜单中 Tag 查询和同步应绑定的具体 `menu_info.identification`；禁止未经数据核对自行新造权限码」。**具体 identification 以核对结果为准**：若后端确认沿用既有权限，直接复用对应常量；若后端确认是新锚点，再在 `permissions-meta.ts` 登记映射。设计阶段不猜测具体权限码。

### 2.8 API 封装与类型

#### 2.8.1 `src/api/repo/url.ts` 新增常量

沿用现有 `CODE_REPO` 拼接风格（`src/api/urls.ts` 中 `CODE_REPO = GATEWAY + '/openlibing-coderepo'`，与 `BRANCH_LIST`/`SYNC_REPO_BRANCH` 等一致）：

```ts
// ---- Tag ----
export const TAG_LIST = CODE_REPO + "/repo/tag/list";
export const TAG_FILTER_META = CODE_REPO + "/repo/tag/filter-meta";
export const SYNC_REPO_TAG = CODE_REPO + "/project-repo/sync-repo-tag";
```

> 网关前缀（`GATEWAY`/`CODE_REPO`）沿用既有定义，不在本文件写死；若后端网关路由有变更，以 `urls.ts` 现有配置为准。

#### 2.8.2 `src/api/repo/tag.ts` 重写

当前 `tag.ts` 导出的是分支接口误用（`queryRepoBranch({ branchType: '1' })`），整体重写为：

```ts
export function queryTagList(data: TagListParams): Promise<PageResult<TagInfo>> { ... }        // POST TAG_LIST
export function queryTagFilterMeta(data: TagFilterMetaParams): Promise<TagFilterMetaResult> { ... } // POST TAG_FILTER_META
export function syncRepoTag(data: { projectId: number }): Promise<TagSyncStartResult> { ... }   // POST SYNC_REPO_TAG
```

- 函数签名沿用 `api/repo/api.ts` 中既有 `RequestFunc` 泛型与错误处理风格。
- 旧的 `TagManagement.vue` 引用关系一并清理（组件本身不删除，但其对 `tag.ts` 的误用导入需解除，避免编译残留）。

---

## 3. 组件设计

### 3.1 组件清单

| 文件                                               | 操作               | 说明                                                                                               |
| -------------------------------------------------- | ------------------ | -------------------------------------------------------------------------------------------------- |
| `src/views/repo/components/Tags.vue`               | 新增               | Tag 管理页主体（约与 `Branches.vue` 结构对齐）                                                     |
| `src/views/repo/index.vue`                         | 修改               | 新增页签、路由判定、URL 隔离、`tag*` 状态透传                                                      |
| `src/router/index.ts`                              | 修改               | 新增 `reposTag` 子路由                                                                             |
| `src/api/repo/tag.ts`                              | 重写               | 三接口封装 + TS 类型                                                                               |
| `src/api/repo/url.ts`                              | 修改               | 三常量                                                                                             |
| `src/components/CategorySearch/CategorySearch.vue` | 增强（向后兼容）   | 新增可选 emit `category-open`                                                                      |
| `src/components/Empty.vue`                         | 增强（向后兼容）   | 新增可选 `text` prop（默认「暂无相关内容！」），Tag 页传「暂无 Tag 数据」/「未找到符合条件的 Tag」 |
| `src/constants/permissions-meta.ts`                | 修改（待实测项 6） | 登记 Tag 同步权限锚点常量                                                                          |

### 3.2 `Tags.vue` 骨架

```vue
<template>
  <div class="tag-manage">
    <!-- 工具栏：同步 Tag + 提示 -->
    <div class="tag-toolbar">
      <el-tooltip placement="top" :content="syncTagTip">
        <el-button
          type="primary"
          :loading="syncTagLoading"
          @click="onSyncTagClick"
          >同步 Tag</el-button
        >
      </el-tooltip>
    </div>

    <!-- 筛选工具栏 -->
    <div class="tag-search-toolbar">
      <CategorySearch
        v-model="tagSearchModel"
        :categories="tagSearchCategories"
        @change="onTagFilterChange"
        @category-open="onTagCategoryOpen"
      />
      <el-button :icon="Refresh" @click="onRefreshClick">刷新</el-button>
      <ColumnSetting v-model="visibleColumns" :columns="allColumns" />
    </div>

    <!-- 表格 -->
    <el-table
      v-loading="tagListLoading"
      :data="tagRows"
      row-key="id"
      @sort-change="onSortChange"
    >
      <!-- 各列见 2.5.4 -->
      <template #empty>
        <Empty
          :text="hasTagFilter ? '未找到符合条件的 Tag' : '暂无 Tag 数据'"
        />
      </template>
    </el-table>

    <!-- 分页 -->
    <el-pagination
      v-model:current-page="tagPageNum"
      v-model:page-size="tagPageSize"
      ...
    />
  </div>
</template>
```

关键状态（`<script setup>`）：

```ts
const tagSearchModel = ref<TagSearchModel>({
  platforms: [],
  repoNameLike: "",
  tagNameLike: "",
  platformCreateBys: [],
});
const tagRows = ref<TagInfo[]>([]);
const tagListLoading = ref(false);
const tagTotal = ref(0);
const tagPageNum = ref(1);
const tagPageSize = ref(10);
const tagSortField = ref<"repoName" | "tagName" | "platformCreateTime">(
  "platformCreateTime",
);
const tagSortOrder = ref<"asc" | "desc">("desc");
const tagFilterMeta = ref<Record<string, FilterMetaOption[]>>({});
const latestTagListRequestId = ref(0);
const latestTagFilterMetaRequestId = ref(0);
const syncTagLoading = ref(false);
const syncProgressVisible = ref(false);
```

- `tagSearchCategories` 由维度定义 + `tagFilterMeta` 计算生成（checkbox 维度 options 带 `count`），对齐分支页 `branchSearchCategories`。
- props：`project`、`modelValue`、`initialFilter`（来自 URL `tag*` Query）；emits：`update:modelValue`、`filter-change`（筛选变化），分类编辑面板打开事件由内部监听 `CategorySearch` 的 `category-open` 承载（见 3.2 骨架），不下发到页签层。

---

## 4. 数据模型（前端 TS 类型）

对齐后端 VO（类名与字段以 coderepo `RepoTagVO` / `QueryProjectTagDTO` / `TagSyncResultDTO` 为准，filter-meta 响应为后端 2.3 定义的 `filterMeta.<dimension>.{items, truncated}` 结构）：

```ts
// 平台取值（后端契约小写枚举）
type TagPlatform = "gitcode" | "gitee" | "github";

// 页面筛选状态（与独立 tag* URL Query 一一映射）
export interface TagSearchModel {
  platforms: TagPlatform[];
  repoNameLike: string;
  tagNameLike: string;
  platformCreateBys: string[];
}

// 列表项（对应后端 RepoTagVO）—— 字段与后端 design.md 2.2 建议响应逐一对应
export interface TagInfo {
  id: string; // Tag 唯一标识（雪花 ID 序列化为字符串），row-key
  platform: TagPlatform; // 代码托管平台（gitcode/gitee/github，小写）
  repoId: number; // 仓库 ID（repo_info.id，INT；示例值 20001）
  repoName: string; // 仓库展示名（repo_info 展示名，排序键之一）
  repoUrl: string; // 仓库地址（代码仓列跳转）
  tagName: string; // Tag 名称（排序键之一）
  tagUrl: string; // Tag 页链接（服务端按平台 URL 规则组装，前端不自行拼接）
  commitSha: string; // commit 完整 SHA（前端展示前 7 位）
  commitUrl: string; // Commit 页链接（服务端组装）
  tagMessage: string | null; // 说明；平台未返回为 null，前端按 `--` 展示
  platformCreateBy: string | null; // 平台侧创建人；null → `--`，禁止用 Commit 作者冒充
  platformCreateTime: string | null; // 平台侧创建时间，ISO-8601 带时区偏移
  // （如 "2026-12-02T10:00:00+08:00"，后端统一存 UTC、序列化带偏移）；
  // null → `--`，页面展示时区由前端按平台统一策略处理
}

// 列表请求（QueryProjectTagDTO 前端侧）—— 对应后端 design.md 2.2 建议请求
export interface TagListParams {
  projectId: number; // 必填，当前项目 ID（与请求 JSON 数字口径一致）
  platforms?: TagPlatform[]; // 平台过滤（如 ["gitcode", "gitee"]）
  repoNameLike?: string; // 仓库展示名模糊（LIKE 包含匹配）
  tagNameLike?: string; // Tag 名称模糊（LIKE 包含匹配）
  platformCreateBys?: string[]; // 创建人过滤
  pageNum: number; // >= 1
  pageSize: number; // 1 <= pageSize <= 100（前端档位 10/20/50/100）
  sortField?: "repoName" | "tagName" | "platformCreateTime"; // 白名单，禁止 SQL 字段名注入
  sortOrder?: "asc" | "desc"; // 默认 platformCreateTime desc
}

// 通用分页响应（PageResult<T>，与仓内既有结构一致）
export interface PageResult<T> {
  records: T[];
  total: number;
  pageNum: number;
  pageSize: number;
}

// 筛选元数据（对应后端 design.md 2.3 filterMeta 结构）—— 单次多维聚合请求
export interface FilterMetaOption {
  value: string; // 候选值（创建人维度排除 null/空串）
  label: string; // 展示名
  count: number; // 当前筛选组合下的命中数（排除该维度自身已选值）
}
export type TagFilterMetaDimension = "platform" | "platformCreateBy"; // 白名单维度
export interface TagFilterMetaParams extends Omit<
  TagListParams,
  "projectId" | "pageNum" | "pageSize" | "sortField" | "sortOrder"
> {
  projectId: number; // 必填；筛选元数据与列表使用同一项目授权范围
  filterMetaDimensions?: TagFilterMetaDimension[]; // 仅允许 platform / platformCreateBy
}
export interface TagFilterMetaResult {
  filterMeta: Partial<
    Record<
      TagFilterMetaDimension,
      {
        items: FilterMetaOption[]; // 单维度最多 100 项
        truncated: boolean; // true 表示结果被截断
      }
    >
  >;
}

// 同步启动结果：终态统计不在启动响应中返回
export interface TagSyncStartResult {
  taskId: string; // 异步任务标识（前端复用 querySyncProgress 轮询进度）
  total?: number; // 任务初始化完成时可返回，否则由进度接口补齐
}

// querySyncProgress 终态结果—— 对应后端 design.md 2.4 失败摘要口径
export interface TagSyncFailReason {
  repoId: number;
  repoName: string; // 仓库展示名
  reason: string; // 脱敏错误分类，不回显 Token/header
}
export interface TagSyncProgressResult {
  taskId: string;
  total: number;
  successCount: number;
  failCount: number;
  failReasons: TagSyncFailReason[]; // 全部成功时为空数组
}

// 网关标准响应包裹（DataResult，与现有 apiClient 拦截约定一致）
export interface DataResult<T> {
  code: number;
  msg: string;
  data: T;
}
```

> `commitSha` / `tagUrl` / `commitUrl` 保持非空：后端设计已约定无法解析 Commit 的 Tag 记录日志后跳过入库，因此列表 VO 只返回可解析且链接完整的记录；前端不再定义与该约定冲突的 nullable 类型。

> 字段映射口径：
>
> - `id` 为字符串而非数值（后端设计中 Tag 主键为 `String`），前端 `row-key="id"` 直接使用。
> - `repoName` 排序由服务端映射仓库展示名并追加 `repo_id、id` 稳定键；`tagName` 追加 `id`；`platformCreateTime` 排序时空值无论升降序均置底并追加 `id` —— 前端只传 `sortField/sortOrder`，不感知排序 SQL。
> - `platformCreateTime` 空值语义 `null`（后端不返回空串），前端统一按 `--` 处理。

---

## 5. 性能设计

| 项               | 措施                                                                             |
| ---------------- | -------------------------------------------------------------------------------- |
| filter-meta 聚合 | 平台/创建人维度每轮合并为一次请求（2.4.2），避免按列重复调用                     |
| 请求竞态         | `latestTagFilterMetaRequestId` + `latestTagListRequestId` 单调递增，丢弃过期响应 |
| 列表请求防抖     | 文本模糊筛选（repo/tag 名称）输入变更后 300ms 防抖再请求                         |
| 首屏             | 一次 `tag/list` + 一次聚合 `filter-meta`，不随维度数量线性增加请求               |
| 分页/排序        | 变化仅刷新列表，不重建 `Tags.vue`（`v-show` 保状态）                             |
| 同步进度         | 复用仓库页 `querySyncProgress` 轮询（轮询间隔与现有实现一致），离开页签停止轮询  |

---

## 6. API 接口设计（前端调用契约）

> 完整字段与语义以 `openlibing-coderepo` 后端 `design.md` 第 2、6 章为准，此处为前端侧调用视图（含请求/响应 JSON 示例，字段名与后端 DTO/VO 一致）。所有响应均包在网关标准 `DataResult { code, msg, data }` 内。三个接口均经 gateway 登录、CSRF、菜单权限；`userId` 由网关注入，前端不传。

### 6.1 查询列表 `POST /repo/tag/list`

- 用途：项目维度 Tag 分页列表。
- 身份：`userId` 由网关注入；前端不传。
- 请求（QueryProjectTagDTO）：

```json
{
  "projectId": 10001,
  "platforms": ["gitcode", "gitee"],
  "repoNameLike": "coderepo",
  "tagNameLike": "v1.2",
  "platformCreateBys": ["release-bot"],
  "pageNum": 1,
  "pageSize": 20,
  "sortField": "platformCreateTime",
  "sortOrder": "desc"
}
```

- 响应 `data`（PageResult\<TagInfo\>，`records` 每条含 `tagUrl`/`commitUrl`，由服务端按平台 URL 规则组装并编码）：

```json
{
  "records": [
    {
      "id": "1934512345678901248",
      "platform": "gitcode",
      "repoId": 20001,
      "repoName": "openlibing-coderepo",
      "repoUrl": "https://gitcode.com/openlibing/openlibing-coderepo",
      "tagName": "v1.2.0",
      "tagUrl": "https://gitcode.com/openlibing/openlibing-coderepo/tree/v1.2.0",
      "commitSha": "0123456789abcdef0123456789abcdef01234567",
      "commitUrl": "https://gitcode.com/openlibing/openlibing-coderepo/commit/0123456789abcdef0123456789abcdef01234567",
      "tagMessage": "release 1.2.0",
      "platformCreateBy": "user",
      "platformCreateTime": "2026-12-02T10:00:00+08:00"
    }
  ],
  "total": 1,
  "pageNum": 1,
  "pageSize": 20
}
```

- 参数约束：`projectId` 必填；`pageNum >= 1`；`1 <= pageSize <= 100`；`sortField` 仅允许 `repoName/tagName/platformCreateTime`，`sortOrder` 仅允许 `asc/desc`，默认 `platformCreateTime desc`。前端将 `projectId` 由 `project.value?.projectId` 填入。

### 6.2 查询筛选元数据 `POST /repo/tag/filter-meta`

- 用途：聚合查询平台、创建人筛选候选项和当前组合条件下的预览计数（对齐分支管理模式）。
- 请求：复用列表筛选字段（忽略分页与排序），通过 `filterMetaDimensions` 声明本次需要的维度，**仅允许 `platform`、`platformCreateBy`**；代码仓/名称走模糊文本输入，不属于候选项维度。

```json
{
  "projectId": 10001,
  "platforms": ["gitcode"],
  "repoNameLike": "coderepo",
  "tagNameLike": "v1",
  "platformCreateBys": [],
  "filterMetaDimensions": ["platform", "platformCreateBy"]
}
```

- 响应 `data`（TagFilterMetaResult）：

```json
{
  "filterMeta": {
    "platform": {
      "items": [{ "value": "gitcode", "label": "GitCode", "count": 12 }],
      "truncated": false
    },
    "platformCreateBy": {
      "items": [
        { "value": "release-bot", "label": "release-bot", "count": 9 },
        { "value": "chenning", "label": "chenning", "count": 4 }
      ],
      "truncated": false
    }
  }
}
```

- 语义（前端直接渲染，不做二次过滤）：
  - 候选项限定在当前用户对 `projectId` 可访问仓库范围内；其他已选维度、代码仓关键字、Tag 名称参与计数；当前维度自身已选值不参与该维度候选查询（支持继续增选）。
  - `platform_create_by IS NULL` 或空串不返回候选项；单维度最多 100 项，`truncated` 标识是否截断。
- 前端调用时机：页面挂载、刷新、筛选变化或候选编辑器打开时，以一次请求聚合两个维度（2.4.2）。

### 6.3 手动同步 Tag `POST /project-repo/sync-repo-tag`

- 用途：手动触发项目维度 Tag 全量同步，覆盖当前项目全部可访问仓库。
- 请求（body 仅 `projectId`；`userId/userName` 由网关或服务端上下文提供，前端不伪造身份）：

```json
{ "projectId": 10001 }
```

- 启动响应 `data`（TagSyncStartResult）：

```json
{
  "taskId": "1934512999999999999",
  "total": 12
}
```

`total` 可省略。终态由 `querySyncProgress` 返回（字段映射到 `TagSyncProgressResult`）：

```json
{
  "taskId": "1934512999999999999",
  "total": 12,
  "successCount": 10,
  "failCount": 2,
  "failReasons": [
    { "repoId": 20003, "repoName": "openlibing-cicd", "reason": "平台限流" }
  ]
}
```

- 后端异步执行：启动接口返回 `taskId`（以及可选 `total`）后，前端复用 `querySyncProgress` 轮询获取执行中进度与终态（2.6）。`successCount`、`failCount`、`failReasons` 仅在进度接口终态中使用；`failReasons` 使用 `repoId`、仓库名和脱敏错误分类，不回显 Token/header。

### 6.4 错误码口径（前端统一展示）

| 类型            | 后端口径                                | 前端处理                                                      |
| --------------- | --------------------------------------- | ------------------------------------------------------------- |
| 参数非法        | 指明字段与允许范围，不回显 SQL/平台响应 | 按 `msg` 展示；如为已知参数问题可本地拦截（如 pageSize 越界） |
| 无权限 / 不存在 | 统一信息，避免资源探测                  | 统一 toast/MessageBox 展示，不区分「无权限」与「不存在」      |
| 同步进行中      | 返回可识别业务状态，不重复启动          | 提示「同步任务进行中」并禁用按钮，不重复发起                  |
| 平台失败        | 返回平台类型、仓库展示名、错误分类      | 单仓失败不阻塞页面；同步终态摘要中展示原因列表                |

---

## 7. 安全设计

| 项       | 措施                                                                                                                                                                                                                                            |
| -------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 权限     | 页面访问走菜单权限；同步按钮绑定写权限锚点（identification 待实测项 6），未授权禁用+提示                                                                                                                                                        |
| 跳转链接 | `repoUrl` / `tagUrl` / `commitUrl` 均先经统一 `safeExternalUrl` 校验，仅允许 `http:` / `https:`；不合法时渲染 `--` 且不生成 `<a>`。合法链接使用 `target="_blank" rel="noopener noreferrer"`；`dealRepoUrl` 仅负责展示文本，不作为 href 安全校验 |
| XSS      | 表格单元格一律走 Vue 插值渲染，不拼接 `v-html`；说明列使用 `show-overflow-tooltip` 原生展示                                                                                                                                                     |
| CSRF     | 同步为写操作，沿用子应用统一的 `apiClient` 鉴权头与 CSRF 防护，不额外开放匿名访问                                                                                                                                                               |
| 敏感信息 | 列表仅返回 Tag 元数据，不含仓库凭据；前端不做任何 Token/密钥存储                                                                                                                                                                                |

---

## 8. 交互与文案（对齐 design-review.html）

| 场景           | 文案 / 行为                                                                                                                                                      |
| -------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 页签           | 仓库管理 / 分支管理 / **Tag 管理**                                                                                                                               |
| 同步按钮提示   | 「为保证数据一致性，代码托管平台新增、删除或修改 Tag 后，需同步至 openLiBing。系统支持手动同步；除手动同步外，每天 12:00 和 00:00 定时同步所有项目仓库的 Tag。」 |
| 同步发起       | toast「同步任务已提交：N 个仓库，后台执行中」                                                                                                                    |
| 同步终态       | 全成功「同步完成：N 个仓库全部成功」；部分成功「同步完成：成功 X 个 / 失败 Y 个」+ 原因列表；全失败「同步失败：共 N 个仓库，全部失败」+ 原因列表                 |
| 刷新           | toast「列表已刷新，当前筛选条件保持不变」                                                                                                                        |
| 排序           | 「代码仓已按升序/降序排列」「名称已按升序/降序排列」「创建时间已按升序/降序排列」                                                                                |
| 空态（无筛选） | 「暂无 Tag 数据」                                                                                                                                                |
| 空态（有筛选） | 「未找到符合条件的 Tag」                                                                                                                                         |
| 筛选器         | 「点击添加筛选条件」；已选条件以 token 展示并支持单项删除；继续添加提示「继续添加筛选条件」                                                                      |
| 文本筛选提示   | 「支持模糊匹配」                                                                                                                                                 |
| 表格空值       | 统一 `--`                                                                                                                                                        |
| Commit 展示    | 等宽字体，展示 SHA 前 7 位，点击跳 `commitUrl` 新窗口                                                                                                            |

---

## 9. 自检核对表

- [ ] `reposTag` 子路由与宿主路由/菜单登记完成，`/apps/repos/tag` 可达且菜单可见性正确
- [ ] `index.vue` 三个页签切换：Tag ↔ 分支互切时，`tag*` 与 `branchFilter` Query 互不清空、互不串键
- [ ] 刷新/分享 URL 后，`tag*` Query 恢复筛选、排序、分页
- [ ] 列表、排序（三列）、分页（4 档每页条数）行为正确，默认按创建时间降序
- [ ] CategorySearch 四维度 + 表头 ColumnFilter 联动一致；平台/创建人候选带 count 且每轮仅一次聚合请求
- [ ] 空态两文案按「是否有筛选条件」正确切换
- [ ] 同步按钮：权限校验、发起 toast、进度轮询、三种终态摘要 + 失败原因展示；同步中按钮禁用
- [ ] 从代码度量/UT 覆盖率详情返回 Tag 页，筛选与分页状态保留（`v-show` + `tagPaneKey` 行为正确）
- [ ] 旧 `tag.ts` 误用分支接口的导入已解除，无编译残留
- [ ] `CategorySearch` / `Empty` 增强为向后兼容，既有页面（仓库列表、分支页等）回归无异常
- [ ] 代码规范：经 `coding-standards` 前端规范检查；类型、文案集中管理

---

## 10. 待实测项（与后端对齐）

| #   | 事项                                                            | 责任方 | 说明                                                                             |
| --- | --------------------------------------------------------------- | ------ | -------------------------------------------------------------------------------- |
| 1   | Tag 同步权限锚点的 `menu_info.identification`                   | 后端   | 禁止前端自行造码；确认后前端登记 `permissions-meta.ts` 常量并接入同步按钮（2.7） |
| 2   | 同步进度接口契约（`querySyncProgress` 对 Tag 任务的入参/字段）  | 前后端 | 与现有仓库同步进度字段是否一致，联调确认                                         |
| 3   | `filter-meta` 在「带筛选条件」与「不带」两种请求下的 count 口径 | 后端   | 前端按返回渲染，无需适配分支页口径                                               |
| 4   | 网关路由前缀（`openlibing-coderepo`）与超时设置                 | 前后端 | 同步接口可能长耗时，确认超时与重试策略                                           |

---

## 11. 三个同步入口的并发交互（本轮增量设计）

### 11.1 状态原则

「同步仓库」「同步分支」「同步 Tag」是三个并列的用户操作，前端不做跨按钮互斥。每个入口仅绑定自己的 `loading`、请求错误与进度展示：

| 触发入口 | 自身状态                               | 其他按钮   | 进度归属                                           |
| -------- | -------------------------------------- | ---------- | -------------------------------------------------- |
| 同步仓库 | `syncRepoLoading`                      | 保持可点击 | 仓库同步进度；内部 Tag 阶段也不展示为独立 Tag 任务 |
| 同步分支 | `syncRepoLoading`（Branches 组件局部） | 保持可点击 | 分支入口自身响应/进度                              |
| 同步 Tag | `syncTagLoading`                       | 保持可点击 | Tag 专项进度                                       |

后端负责同项目 Tag 单飞：因此“按钮允许点击”不等于后台重复执行。若独立 Tag 请求命中完整同步正在执行的 Tag 阶段，前端展示后端返回的正在执行提示并恢复 `syncTagLoading=false`，不修改仓库同步状态。

### 11.2 组件边界

- `index.vue` 只管理仓库同步状态。
- `Branches.vue` 只管理分支同步状态。
- `Tags.vue` 只管理 Tag 同步状态与 `SyncTaskType.TAG` 轮询。
- 禁止引入全局 `isAnySyncing`、按钮组统一 disabled 或用仓库进度推断 Tag 按钮 loading。

### 11.3 验收矩阵

1. 仓库同步 loading 时切到分支/Tag 页，对应按钮仍可点击。
2. Tag 同步 loading 时仓库/分支按钮仍可点击。
3. 同项目并发请求由后端合并后，页面只在原始触发按钮展示进度。
4. 后端返回“正在同步”时只结束当前请求按钮 loading 并提示，不启动虚假进度。
5. 不新增专项重试 UI；失败后用户仍可再次点击现有 Tag 按钮发起普通任务。

---

## 12. Tag 管理体验修复增量设计

### 12.1 独立地址与刷新恢复

子应用已经注册 `/tag`（`reposTag`），但微前端宿主双向映射必须同时登记：

```ts
const hostRouteMap = {
  // existing mappings
  "/tag": "/apps/repos/tag",
};
```

宿主路径 `/apps/repos/tag` 反向映射到子应用 `/tag`。刷新、分享和宿主侧路由变化均以 `reposTag` 恢复页面；`tag*` Query 原样透传，不回退到 `/branch`。

### 12.2 平台筛选与元数据单次聚合

「代码托管平台」列表头增加 `ColumnFilter`，与 `CategorySearch` 共用 `platformsFilter`。任一入口确认或重置后，统一执行列表查询、元数据刷新和 URL 状态同步，不维护第二份平台筛选状态。

筛选元数据请求固定聚合两个白名单维度：

```ts
filterMetaDimensions: ["platform", "platformCreateBy"];
```

页面初始化、手动刷新和筛选条件变化时，每轮只发一个 `/repo/tag/filter-meta` 请求。响应同时更新 `tagMetaState.platform` 与 `tagMetaState.platformCreateBy`；使用全局递增 request id 丢弃过期响应。失败时保留已有候选，平台无缓存时回退静态三平台，创建人保持空列表；单次失败只提示一次。

本轮不修改后端路径、字段或返回结构。`openlibing-coderepo` 已允许 `filterMetaDimensions` 同时传多个值。

### 12.3 代码仓展示口径

代码仓单元格展示值按以下顺序确定：

1. `dealRepoUrl(repoUrl)` 提取 `owner/repo`，与分支管理一致；
2. URL 不可解析时回退服务端 `repoName`；
3. 两者均为空时显示 `--`。

跳转地址仍使用服务端原始 `repoUrl`，只允许安全的 HTTP/HTTPS 链接；展示文本解析不参与链接拼装，也不改变后端 `repoNameLike` 筛选契约。

### 12.4 说明 Tooltip

说明单元格保持单行省略，悬浮时使用专用 Tooltip 内容容器：建议宽度 `480px`、最大高度 `240px`，启用 `white-space: pre-wrap`、`overflow-wrap: anywhere` 和纵向滚动。普通短文本不增加多余浮层；空值继续显示 `--`。超长 PGP 签名、无空格摘要和多行文本均不得横向撑满页面。

### 12.5 影响面与安全结论

| 仓/组件                | 结论           | 依据                                                                               |
| ---------------------- | -------------- | ---------------------------------------------------------------------------------- |
| `openlibing-repos-web` | 需代码改动     | `App.vue` 路由映射、`Tags.vue` 筛选/展示/Tooltip、相关测试                         |
| `openlibing-coderepo`  | 依赖但无需改动 | 既有 `/repo/tag/filter-meta` 支持多维 `filterMetaDimensions`；列表已返回 `repoUrl` |
| `openlibing-gateway`   | 依赖但无需改动 | 未新增或修改 HTTP 路径、鉴权、豁免或限流规则                                       |
| `openlibing-framework` | 依赖但无需改动 | 未新增菜单权限锚点或共享主数据字段                                                 |
| `openlibing-common`    | 依赖但无需改动 | 沿用既有 `DataResult`，无公共返回结构变化                                          |
| `openlibing-docs`      | 更新设计归档   | 本目录五件套与自验证文档增量更新                                                   |

无数据库、Nacos、APIG、RabbitMQ、Redis、OBS、xxl-job、CCE 或 LTS 变更；无敏感字段新增；外部文本仍由 Vue 文本插值转义，不使用 `v-html`。
