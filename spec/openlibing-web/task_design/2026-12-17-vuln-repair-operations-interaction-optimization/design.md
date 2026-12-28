# 漏洞修补作业页面交互优化设计

## 1. 设计约束

1. 以 `openlibing-web` 的 `cve_vuln` 分支当前本地实现为准，基线为 `15696ce61`，改动尚未提交。
2. 仅调整 Vue 组件展示、局部 UI 状态和样式，不新增业务 API，不改变既有接口参数及返回结构。
3. 复用当前 Vue 3、TypeScript、Element Plus 和模块内样式方案，不引入新依赖。
4. 展示状态与业务数据状态分离，折叠操作不得复用视图选择或列表刷新流程。

## 2. 总体方案

本次采用“根页面统一布局、作业容器管理侧栏可见性、侧栏组件管理分组折叠”的分层方案：

```text
vulnRepair/index.vue
├── SLO 看板 / 预警看板 / 漏洞修补作业页签
├── 公共内容区与漏洞等级标签
└── Operations（v-show 常驻）
    ├── viewsCollapsed：整个侧栏是否收起
    ├── ViewSidebar（组件实例常驻）
    │   ├── 根节点 v-if="!collapsed"
    │   ├── collapsedTypes：分组折叠集合
    │   └── 视图选择及管理事件
    └── 工具栏 / 筛选 / 表格 / 分页
        └── 收起态显示“展开视图”按钮
```

该方案不引入全局状态或持久化，状态归属与实际控制范围一致。

## 3. 组件职责

### 3.1 漏洞修补根页面

文件：`apps/web-openlibing/src/views/cve/vulnRepair/index.vue`

- 删除子页签内容区重复的公共标题，保留原有页签结构及内容卡片。
- 调整漏洞等级首个标签、删除图标和 `+N` 标签样式。
- 保持原等级删除逻辑，`removeLevel(levels[0])` 的业务行为不变。
- 继续通过 `v-show="!detailRow && activeSubTab === 'vulnFix'"` 挂载 `Operations`，使作业组件在页签切换及详情往返时不被销毁。

### 3.2 作业页面容器

文件：`apps/web-openlibing/src/views/cve/vulnRepair/operations/index.vue`

- 新增页面级局部状态 `viewsCollapsed = ref(false)`，默认展开，不跨刷新持久化。
- 向 `ViewSidebar` 传入 `collapsed`，并监听 `togglePanel` 切换状态。
- 侧栏收起时在工具栏左侧展示“展开视图”按钮，点击后将 `viewsCollapsed` 设为 `false`。
- 保持 `ViewSidebar` 组件挂载，避免整个侧栏收起时丢失其内部分组折叠状态。
- 调整主区域布局、动态表格高度和分页间距；`buildQuery`、`fetchRows`、`reloadRows` 的查询契约不变。

### 3.3 视图侧栏

文件：`apps/web-openlibing/src/views/cve/vulnRepair/operations/ViewSidebar.vue`

- 通过可选 `collapsed` prop 接收整体收起状态，并声明 `togglePanel` 事件。
- 根节点使用 `v-if="!collapsed"` 控制侧栏 DOM 是否渲染。该 `v-if` 位于子组件内部，不会由父组件卸载 `ViewSidebar` 实例。
- 使用 `collapsedTypes: ref<Set<ViewType>>` 管理各分组折叠状态，折叠操作仅更新该集合。
- 分组名称左侧使用 chevron 表示展开/收起。
- 组名旁按实际可见性展示图标：系统组无图标、个人组为锁、公开组为地球。
- 非系统组展开时显示排序和新增入口，收起时隐藏；系统组维持现有只读管理方式。
- 侧栏容器、标题栏、视图行和选中态采用统一卡片视觉。

### 3.4 视图配置与看板

- `operations/config.ts`：`VIEW_GROUP_LABELS` 使用“系统视图 / 个人视图 / 公开视图”短文案，视图类型和权限语义不变。
- `sloDashboard/index.vue`、`warningDashboard/index.vue`：仅补齐与作业页一致的内容区内边距，不改变看板数据及图表逻辑。

## 4. 状态模型与生命周期

| 状态                                        | 持有位置               | 默认值     | 作用范围                   | 持久化     |
| ------------------------------------------- | ---------------------- | ---------- | -------------------------- | ---------- |
| `viewsCollapsed`                            | `operations/index.vue` | `false`    | 整个视图侧栏显示/隐藏      | 否         |
| `collapsedTypes`                            | `ViewSidebar.vue`      | 空折叠集合 | 系统/个人/公开分组展开状态 | 否         |
| `currentViewId`、筛选、排序、分页、列表数据 | 作业页面既有逻辑       | 沿用原逻辑 | 作业查询及展示             | 沿用原逻辑 |

### 4.1 收起整个侧栏

1. 用户点击侧栏收起入口。
2. `ViewSidebar` 触发 `togglePanel`。
3. 父组件切换 `viewsCollapsed`。
4. 侧栏根节点停止渲染，工具栏出现“展开视图”。
5. 不进入 `onSelectView`，不修改查询条件，不调用作业列表查询。

### 4.2 展开整个侧栏

1. 用户点击工具栏“展开视图”。
2. 父组件将 `viewsCollapsed` 设为 `false`。
3. 侧栏根节点重新渲染，组件实例及 `collapsedTypes` 保持原值。
4. 当前视图、筛选、排序、分页和列表数据不因展开动作改变。

### 4.3 折叠单个分组

1. 用户点击组名左侧折叠图标。
2. `toggleCollapse` 仅增删 `collapsedTypes` 中对应的 `ViewType`。
3. 当前分组切换展示状态，非系统组管理入口仅在展开时显示。
4. 不触发视图选择和列表查询，不影响其他分组。

### 4.4 页签、详情与刷新

- `Operations` 由 `v-show` 控制可见性，切换子页签或进入详情只隐藏其 DOM，不销毁组件。
- 从详情返回后，沿用隐藏前的侧栏和列表状态，不因返回重新调用作业列表接口。
- 页面刷新或整个页面组件被重新创建后，局部 ref 重新初始化，侧栏恢复展开，分组状态不保留。

## 5. 与视图查询的隔离

视图选择与折叠是两条独立交互链路：

```text
选择视图 → onSelectView → 设置当前视图/应用筛选 → 构建查询 → 请求列表
折叠分组 → toggleCollapse → 更新 collapsedTypes
收起侧栏 → togglePanel / 展开按钮 → 更新 viewsCollapsed
```

因此，折叠类交互不得调用 `onSelectView`，也不得隐式执行筛选重置、分页重置或列表刷新。视图选择及视图管理继续沿用原有权限、参数和错误处理。

## 6. 关键视觉规格

| 区域               | 规格                                                   |
| ------------------ | ------------------------------------------------------ |
| 三个子页签内容区   | 内边距 `14px 20px 24px`                                |
| 作业侧栏与主内容区 | 间距 `24px`                                            |
| 视图侧栏           | 宽 `280px`，`1px #DCDFE6` 描边，`4px` 圆角，高度随内容 |
| 侧栏标题栏         | 高 `38px`，背景 `#E9EEF5`                              |
| 等级首项标签       | 背景 `#F1F7FE`，描边 `#BED8F9`，蓝色文字，`4px` 圆角   |
| 等级删除图标       | `#D9E9FB` 圆形底，蓝色关闭符号                         |
| `+N` 标签          | 背景 `#E9EEF5`，文字 `#575D6C`，无描边，`2px` 圆角     |
| 选中视图行         | 背景 `#F1F7FE`，`4px` 圆角，`13px` 蓝色视图名          |
| 表格与分页         | 间距 `20px`                                            |
| 表格动态高度       | 底部分页预留量之外增加 `24px` 空间                     |

## 7. 文件影响清单

| 文件                                                                      | 改动性质                                 |
| ------------------------------------------------------------------------- | ---------------------------------------- |
| `apps/web-openlibing/src/views/cve/vulnRepair/index.vue`                  | 公共标题、等级标签样式及内容区布局       |
| `apps/web-openlibing/src/views/cve/vulnRepair/operations/ViewSidebar.vue` | 侧栏整体收起、分组交互、图标及卡片样式   |
| `apps/web-openlibing/src/views/cve/vulnRepair/operations/index.vue`       | 收起状态、展开入口、作业区/表格/分页布局 |
| `apps/web-openlibing/src/views/cve/vulnRepair/operations/config.ts`       | 视图分组短文案                           |
| `apps/web-openlibing/src/views/cve/vulnRepair/sloDashboard/index.vue`     | 内容区内边距                             |
| `apps/web-openlibing/src/views/cve/vulnRepair/warningDashboard/index.vue` | 内容区内边距                             |

## 8. 兼容性、风险与后续项

- **接口兼容**：无新增或变更 API，列表、视图和权限契约沿用现有实现。
- **状态兼容**：新增状态均为组件内局部状态，不影响 URL 分享、刷新恢复或服务端数据。
- **可访问性**：部分侧栏图标仍由 `span/svg` 承载点击交互，键盘操作和完整可访问性补强可后续统一整改。
- **视觉回归风险**：侧栏释放空间后表格列宽、窗口缩放及长视图名仍需页面验证；静态代码核对不能替代浏览器自测。
