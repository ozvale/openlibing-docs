# design — 质量管理模块

## 技术方案

### 模块框架（第一阶段）

采用独立整页路由（无 tab 容器，`quality-index.vue` 已删除）：两页面后续通过 iframe 集成到其他平台，不依赖站内导航壳；`/quality` 仅作重定向默认入口（与 `management.ts` 中 `DataConfiguration`/`MetricDetail` 路由先例一致）。路由模块 `src/router/routes/modules/quality.ts` 由 `routes/index.ts` glob 自动合并。背景色使用 Tailwind 任意值类 `bg-[#e2e5f1]`，不复制 `management-index.vue` 的 scoped `.bg` 类（避免样式重复违反铁律）。

### 质量策划页面（第二阶段）

```text
quality-planning.vue          页面布局：上下结构，上=里程碑面板，下=目录面板
├── milestone-panel.vue       顶部：自绘横向里程碑时间轴 + 新增按钮
│   └── milestone-create-dialog.vue  新增弹窗（defineModel 双向绑定可见性）
└── planning-directory-panel.vue     下部：左树（四大分类）+ 右侧三层 el-tabs 内容区
```

- **数据层**：类型 `src/types/quality-planning.ts`（`QualityMilestoneItem` / `MilestoneCreateParams` / `PlanningDirectoryNode`），API `src/api/quality/quality-planning.ts`（ops 网关 `/openlibing-ops/quality/*`，命名遵循 `getMilestoneList`/`createMilestone`/`getPlanningDirectory`/`getPlanningData` 规范）。
- **请求处理**：业务代码统一用 `to` 元组解构，失败提示由 HTTP 拦截器统一处理，组件内不做重复错误提示。
- **mock**：`/mock/quality-planning.mock.ts`（`vite-plugin-mock-dev-server`，`defineMock` + `body` 字段，URL 前缀 `/gateway` 与 `server.proxy` 一致；`/mock` 在 gitignore 中不提交）。新增接口用函数体 `body` 实现 mock 内存追加，便于自测验证列表刷新。
- **表单校验**：`el-form` rules，仅 `milestoneName` required（blur 触发）；日期字段 `value-format="YYYY-MM-DD"`，可清空。
- **目录树**：左树仅渲染四大分类的名称（children 剥离，不展示下层目录、无展开箭头）；点击分类后右侧按层级渲染最多三排 `el-tabs`（有子级才渲染该排），内容区空态跟随最深选中节点；切换上层 tab 时下两层自动重置为首个子项。数据由接口单次下发，前端按 id 逐层查找。

## 影响范围

| 层   | 文件                                                       | 影响                |
| ---- | ---------------------------------------------------------- | ------------------- |
| 新增 | `src/views/quality/*`（第一阶段 3 文件 + 第二阶段 3 组件） | 页面与路由          |
| 新增 | `src/types/quality-planning.ts`                            | 接口类型            |
| 新增 | `src/api/quality/quality-planning.ts`                      | 接口函数            |
| 新增 | `mock/quality-planning.mock.ts`                            | 本地 mock（不提交） |

纯新增文件，不修改既有代码；无权限、部署链路影响；接口为前端约定契约（mock），无外部系统变更。

## 关键决策

- 目录命名 `quality`：与 `management`/`dashboard` 单词风格一致，路径更短。
- 页面独立整页路由（无 tab 容器，`quality-index.vue` 已删除）：两页面后续通过 iframe 集成到其他平台，不依赖站内导航壳；`/quality` 仅作重定向默认入口。独立整页模式与 `management.ts` 中 `DataConfiguration`/`MetricDetail` 路由先例一致。
- 里程碑自绘横向时间轴（Element Plus 无横向 timeline）：`overflow-x-auto` + `min-w-max` 实现里程碑过多时左右滚动；节点实心绿=已完成（显示实际完成时间），空心蓝=未完成；连接线用首/尾节点半宽裁剪避免出头。面板头部点击折叠/展开（箭头旋转指示），新增按钮 `@click.stop` 防止触发折叠。
- 新增弹窗用 `defineModel` 绑定可见性：Vue 3.5 支持，减少 props/emits 样板。
- 目录左树 + 右侧三层 tab 联动：左树仅渲染四大分类的名称（children 剥离，不展示下层目录、无展开箭头）；点击分类后右侧按层级渲染最多三排 `el-tabs`（有子级才渲染该排），内容区空态跟随最深选中节点；切换上层 tab 时下两层自动重置为首个子项。数据由接口单次下发，前端按 id 逐层查找。
- 组件内显式 import API/类型（而非依赖自动导入）：新增导出尚未进入 `auto-imports.d.ts`，显式导入保证 type-check 可独立通过。
- **URL 驱动的项目与里程碑上下文**：页面从 URL query 接收 `projectCode`（项目编码）与 `milestoneName`（里程碑名称），作为后端查询参数贯穿所有接口——`getMilestoneList(projectCode)`、`getPlanningDirectory(projectCode)`、`getPlanningData({ projectCode, milestoneName, nodeId })`。`milestoneName` 在里程碑列表加载后按名称匹配自动选中（不在列表中则忽略）；用户点击其他里程碑时以所点里程碑名称发起新查询。iframe 集成时宿主平台通过 URL 直接指定项目与里程碑入口。
- 里程碑选中状态（id）保留在 `milestone-panel` 内部仅用于高亮；跨组件传递的是 `milestoneName`（后端查询键）。目录面板的三层 tab 状态仍用 `router.replace` 同步 root/l1/l2/l3 query，与 `projectCode`/`milestoneName` 共存（合并式更新，不互相清除）。
- 策划数据内容区：选中里程碑 + 叶子节点才发起查询；返回 `items[]` 渲染表格（计划项/负责人/计划完成时间/状态 tag），无数据显示空态；查询期间 `v-loading`。
