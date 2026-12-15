# lt-project-12 — 技术设计

## 方案概述

分四条相对独立的改动，均在前端应用层完成，不改后端契约：

1. **权限判定切换**：把项目相关页面的操作入口从 `canHandle(auth)` 换成 `appStore.hasOperationPermission(auth)`，并给缺失权限入口（删除项目）补齐 `NoPermissionPopover`。
2. **账号类型扩展**：在 `MEMBER_TYPE_OPTIONS` 中新增 `github`，通过 `excludeProps` 参数把「不需要 GitHub 的页面」排除掉，而不是新增第二份常量。
3. **筛选与分页修正**：反投毒结果页把分页条数与筛选对象绑定、按标签页传 `applicant`；用户看板把 `bindFlag` 参数替换为 `userName`。
4. **页面保活**：移除发布评审静态路由上的 `noKeepAlive`。

## 架构决策

| 决策点                    | 选择                                                                | 原因                                                                                                                                                                                                                                                                                                                                         |
| ------------------------- | ------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 权限判定入口              | `useApp.hasOperationPermission` / `appStore.hasOperationPermission` | `canHandle`（`bootstrap.ts` 全局方法）只看 `user.permissions` 是否包含 auth，属于菜单级扁平判断，无法反映当前社区上下文；`hasOperationPermission` 按 `operationPermissions[auth].rolesByLevel` 做角色级判定，并支持仓库级 `repoIds` 隔离，与后端 `getOperationPermissions` 语义对齐。项目维度操作不传 `repoId`，退化为操作级判定，行为可预期 |
| 无权限交互                | `NoPermissionPopover` + `:disabled`                                 | 沿用项目内既有权限提示组件；有权限时用 `el-tooltip` 包装、无权限时去掉 tooltip，避免 `el-tooltip` 与 `el-popover` 嵌套导致 tooltip 不生效                                                                                                                                                                                                    |
| GitHub 账号类型的排除方式 | `excludeProps` prop（黑名单）                                       | 大多数页面需要 GitHub，仅代码仓成员管理不需要；黑名单比再维护一份白名单常量改动更小，也不会在后续新增账号类型时漏配                                                                                                                                                                                                                          |
| 用户看板筛选参数          | 请求体 `data.userName`                                              | 导出与列表共用同一份筛选状态，`userName` 直接并入 `data`，避免 `params`/`data` 两套取值结构不一致                                                                                                                                                                                                                                            |
| 反投毒「我的申请」筛选    | `applicant: 'true'`                                                 | 后端按布尔语义识别该参数，传字符串 `'true'` 命中「当前登录人」过滤，无需前端再传 `userId`                                                                                                                                                                                                                                                    |
| 发布评审保活              | 删除 `noKeepAlive`                                                  | 该页依赖列表筛选与分页状态，切走即销毁的成本高于保活开销；同模块其他页面均未关闭保活                                                                                                                                                                                                                                                         |

## 涉及文件

| 文件                                                                  | 操作 | 说明                                                                                                                             |
| --------------------------------------------------------------------- | ---- | -------------------------------------------------------------------------------------------------------------------------------- |
| `apps/web-openlibing/src/views/Project/index.vue`                     | 修改 | 4 类操作入口改用 `useApp.hasOperationPermission`；删除项目补充 `NoPermissionPopover`                                             |
| `apps/web-openlibing/src/views/Project/projectUserManage.vue`         | 修改 | 添加/编辑/删除成员改用 `appStore.hasOperationPermission`；新增 GitHub 列；移除「备注」列；`ManagePermGroupDialog` 传入新判定方法 |
| `apps/web-openlibing/src/utils/common.ts`                             | 修改 | `MEMBER_TYPE_OPTIONS` 新增 `github`，统一账号类型文案大小写                                                                      |
| `apps/web-openlibing/src/components/BatchAddMemberDialog.vue`         | 修改 | 新增 `memberTypeOptions` computed，`type === 'repo'` 时过滤掉 `github`                                                           |
| `apps/web-openlibing/src/components/ContactInformation.vue`           | 修改 | 新增 `excludeProps` prop，账号类型下拉按黑名单过滤                                                                               |
| `apps/web-openlibing/src/views/Repos/repoUserManage.vue`              | 修改 | 两处 `ContactInformation` 传入 `:exclude-props="['github']"`                                                                     |
| `apps/web-openlibing/src/views/authorityManagement/user.vue`          | 修改 | 账号列文案统一大小写；新增「GitHub账号用户名」列（`githubLogin`）                                                                |
| `apps/web-openlibing/src/views/manageCenter/UserDashboard/index.vue`  | 修改 | 「是否绑定三方账号」改为「用户名」输入筛选；列定义收敛并修正 GitHub 字段；列表与导出参数改为 `data.userName`                     |
| `apps/web-openlibing/src/views/AntiPoisoning/PoisoningResult.vue`     | 修改 | `handleSizeChange` 写回 `filterLine.pageSize`；`applicant` 按标签页取值                                                          |
| `apps/web-openlibing/src/views/AntiPoisoning/PoisoningDetail.vue`     | 修改 | 跳转 PR 详情补充 `projectId`                                                                                                     |
| `apps/web-openlibing/src/views/AntiPoisoning/components/CodeLine.vue` | 修改 | 暴露 `formatTime` 方法                                                                                                           |
| `apps/web-openlibing/src/router/routes/modules/menu.ts`               | 修改 | 移除 `platform_release` 路由的 `noKeepAlive`                                                                                     |

## 关键代码

### 1. 权限判定切换（项目列表）

```vue
<NoPermissionPopover
  :has-permission="useApp.hasOperationPermission('project_manage:delete')"
  auth="project_manage:delete"
  placement="left"
>
  <el-tooltip
    v-if="useApp.hasOperationPermission('project_manage:delete')"
    effect="dark"
    content="删除项目"
    placement="right"
  >
    <el-button :icon="Delete" link @click="handleDeleteConfirm(scope.row)" />
  </el-tooltip>
  <el-button
    v-else
    :disabled="!useApp.hasOperationPermission('project_manage:delete')"
    :icon="Delete"
    link
    @click="handleDeleteConfirm(scope.row)"
  />
</NoPermissionPopover>
```

### 2. 账号类型黑名单过滤

```ts
// BatchAddMemberDialog.vue：代码仓成员不提供 GitHub 账号类型
const memberTypeOptions = computed(() =>
  props.type === "repo"
    ? MEMBER_TYPE_OPTIONS.filter((item) => item.prop !== "github")
    : MEMBER_TYPE_OPTIONS,
);
```

```ts
// ContactInformation.vue：按 excludeProps 过滤渲染项
MEMBER_TYPE_OPTIONS.filter(
  (item) => !props.excludeProps.includes(item.prop),
).map((item) =>
  h(ElOption, { key: item.prop, label: item.label, value: item.prop }),
);
```

### 3. 反投毒分页与申请人筛选

```js
handleSizeChange(size) {
  this.filterLine.pageSize = size;
  this.filterLine.pageNum = 1;
  this.getPoisoningResult();
},
// ...
applicant: this.currentTag === 'myAplication' ? 'true' : '',
```

### 4. 用户看板筛选参数

```ts
getTableData: {
  data: {
    pageNum: currentPage.value,
    pageSize: pageSize.value,
    ...formInfo.value,
    userName: userName.value,
  },
}
```

## 风险 & 缓解

- **风险**：`hasOperationPermission` 依赖 `appStore.operationPermissions`，若接口未返回或社区切换后未刷新，可能误判为无权限，导致按钮全部禁用。
  **缓解**：该函数内置两级降级（操作级 `hasPermission` → `user.permissions`），接口未就绪时保持旧行为；社区切换本身会触发权限数据重新拉取。
- **风险**：`MEMBER_TYPE_OPTIONS` 增加 `github` 后，未传 `excludeProps` 的页面（项目成员、平台用户）都会多出 GitHub 选项，若后端未同步支持该账号类型会提交失败。
  **缓解**：`githubLogin` / `githubAccountLogin` 字段已在后端返回，说明账号类型已打通；`repoUserManage` 明确排除，避免代码仓侧无对应数据。
- **风险**：用户看板移除 `bindFlag` 后，若有依赖该筛选的运营口径会失效。
  **缓解**：`bindFlag` 与页面需求已不匹配（列定义也已不再输出绑定状态），筛选能力由 `userName` 覆盖；如需保留绑定筛选应以后端新字段另行评估。
- **风险**：反投毒 `applicant: 'true'` 为字符串，若后端按布尔类型严格解析会失效。
  **缓解**：与后端确认按真值语义解析；该改动在测试环境验证「我的申请」标签只返回本人数据。
- **风险**：删除 `noKeepAlive` 会增加单页内存占用。
  **缓解**：仅发布评审单页保活，页面无大列表常驻，影响可控。

## 跨仓影响

无接口契约变更。改动消费的是后端已提供的字段（`githubLogin`、`githubAccountLogin`、`applicant`、`projectId`），`openlibing-framework` / `openlibing-gateway` 等仓无需配合改动；权限判定语义与后端 `getOperationPermissions` 保持一致。
