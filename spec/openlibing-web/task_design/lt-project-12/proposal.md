# lt-project-12

## 需求背景

`lt-project-12` 是 `openlibing-web` 的一轮集中整改分支，围绕「社区（产品/项目）切换后的前端权限管控」与「账号类型体系补齐 GitHub」两条主线，同时修正反投毒、发布评审、用户看板等功能在迭代中暴露的交互与参数缺陷。

核心问题来自缺陷单 [openlibing-framework#233](https://gitcode.com/openlibing/openlibing-framework/issues/233)：切换社区后，在无「项目管理」操作权限的情况下，前端仍可点击「添加项目成员」等按钮，请求发出后由后端拦截。前端只使用了菜单级的 `canHandle` 判断，没有使用按社区上下文计算的操作级权限 `hasOperationPermission`，导致权限判定与实际操作权限不一致。

同时，账号类型体系缺少 GitHub 维度（`MEMBER_TYPE_OPTIONS` 无 `github` 项），项目成员/用户管理列表无法查看 GitHub 账号用户名；用户看板的筛选条件与列定义仍停留在「是否绑定三方账号」的旧形态。

## 功能描述

按提交分组：

### 1. 项目管理操作权限前端生效（`10fba1f83`）

- 项目列表页「编辑 / 成员管理 / 修改项目名称 / 删除项目」统一改用 `useApp.hasOperationPermission(auth)` 判定
- 「删除项目」补充 `NoPermissionPopover` 包裹，无权限时按钮禁用并展示无权限提示（此前删除按钮无任何权限判断）
- 项目成员管理页「添加项目成员 / 编辑 / 删除」改用 `appStore.hasOperationPermission(auth)`，`ManagePermGroupDialog` 同步传入该方法

### 2. 账号类型体系补齐 GitHub（`2868c6e8a`、`cc1edfda5`）

- `MEMBER_TYPE_OPTIONS` 新增 `GitHub账号标识`（`prop: 'github'`），并统一账号类型文案大小写（GitCode / UniPortal / Gitee / OpenUBMC）
- 项目成员管理、平台用户管理列表新增「GitHub账号用户名」列（`githubLogin`）；项目成员列表移除无实际信息的「备注（未登录过本系统）」列
- 代码仓成员管理不提供 GitHub 账号类型：`BatchAddMemberDialog`、`ContactInformation` 新增 `excludeProps`，`repoUserManage.vue` 传入 `['github']`
- 用户看板：移除「是否绑定三方账号」筛选，改为「用户名」模糊筛选（`userName`）；导出接口同步改为在 `data` 中携带 `userName`；列定义收敛为「账号标识 / 用户名 / UniPortal / GitCode / Gitee / GitHub / OpenUBMC 用户名」，并修正 GitHub 字段为 `githubAccountLogin`

### 3. 反投毒结果页缺陷修复（`0243e76df`、`4a9adc45b`）

- 结果列表切换每页条数时改为写回 `filterLine.pageSize`（原先写 `pageSize`，分页组件与请求参数脱节，翻页条数不生效）
- 「我的申请」标签页提交 `applicant: 'true'`（原为写死空串，该标签筛选实际失效）
- 从投毒明细跳转 PR 详情时补充 `projectId`，避免跨项目场景下详情取不到项目上下文
- `CodeLine.vue` 暴露 `formatTime` 方法，修复修订时间无法渲染

### 4. 发布评审页面保活（`0243e76df`）

- 移除 `platform_release` 发布评审路由的 `noKeepAlive: true`，页面切走再切回时保留状态

## 验收标准

- [ ] 切换到无「项目管理」操作权限的社区：项目列表「编辑 / 成员管理 / 修改项目名称 / 删除项目」按钮禁用并提示无权限，无法发起请求
- [ ] 无 `project_user_manage:add` 权限时：项目成员管理页「添加项目成员」按钮禁用并提示无权限
- [ ] 切换回有权限的社区：上述操作按钮恢复可用
- [ ] 项目成员管理、平台用户管理列表展示「GitHub账号用户名」列，无数据显示 `--`
- [ ] 代码仓成员管理页账号类型下拉不含「GitHub账号标识」；项目成员管理页包含
- [ ] 用户看板按「用户名」筛选生效，导出结果与筛选条件一致
- [ ] 反投毒结果页切换每页条数后列表按新条数刷新；「我的申请」标签只展示本人申请
- [ ] 从投毒明细进入 PR 详情能正确带出项目上下文
- [ ] 发布评审页面切走再切回，列表筛选与分页状态保留

## 影响范围

- 模块：`openlibing-web` 仓 `apps/web-openlibing/src` 前端代码
- 文件：12 个文件，+176 / -81
- 接口：无新增后端接口；依赖后端已提供的 `githubLogin`、`githubAccountLogin` 字段与 `applicant=true` 布尔筛选、`projectId` 参数
- 数据：无数据模型 / 存储结构变化
- 安全：涉及前端操作权限管控（鉴权展示层），后端拦截逻辑保持不变
