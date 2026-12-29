# lt-project-12-2 技术设计

## 1. 平台用户删除二次确认弹窗（user.vue）

### 现状问题

`deleteUserByUserId` 使用 `this.$alert(...)` 原生警告框：无信息卡片、无「将移除角色」展示，且与成员管理删除确认弹窗（`projectUserManage.vue` 自定义 `el-dialog`）视觉不一致。

### 方案

将 `$alert` 替换为自定义 `el-dialog`（`v-model="showDeleteConfirm"`），结构对齐成员管理：

```text
[!] 确认删除平台用户？
[红底提示] 删除后将同时移除该平台用户关联的全部角色，该操作不可恢复。
[信息卡片]
  用户名    xxx
  平台账号  gitcode / gitee / openubmc / github（拼接登录名，取非空项）
  将移除以下角色  [角色tag] [角色tag] ...
[取消]  [确定删除(danger)]
```

- 状态与方法：`showDeleteConfirm`（Boolean）、`deleteUserInfo`（当前行）、`userAccounts`（计算登录名拼接）、`openDeleteConfirm(row)` / `cancelDeleteUser()` / `confirmDeleteUser()`
- 删除成功：关闭弹窗、`searchUser()` 刷新、成功 `$message`
- 样式：`user-delete-*` 系列（非 scoped，弹窗挂载 body 下），配色与布局参数与成员管理 `member-delete-*` 一致（危险红 `#f54a45`、标签蓝 `#1668dc`、提示条 `#fef1f1`）

### 兜底 catch（检视修复）

`confirmDeleteUser` 改为 `try / catch / finally`：`catch` 内 `console.error` 记录（ApiClient 拦截器已在业务码非 200 时 `throw` 并 `enabledErrorMsg` 全局弹错，此处仅避免未处理的 Promise 拒绝），`finally` 复位 `deleteSubmitting`。

## 2. 平台用户角色列（user.vue）

### 现状问题

平台用户按角色拍平为「一个用户 N 行角色」，角色列每行显示单个角色文本，多角色用户阅读成本高；角色列与账号列视觉层级不一致。

### 方案：角色标签 + 跨行合并 + 前 5 项 + popover

1. **标签样式**：角色列单元格改用 `el-tag effect="light"`，通过 `--el-tag-bg-color / --el-tag-border-color / --el-tag-text-color` 定制蓝底蓝字（`#eaf2ff / #d6e4ff / #2f6feb`）；
2. **跨行合并**：`userSpanMethod` 将角色列纳入合并区间（`column.label === this.$t('common.userGroupManage')`），合并区间内仅首行（`__roleIndex === 0`）渲染内容，其余行留空——与用户名 / 账号列合并方式一致；
3. **前 5 项 + 弹窗**：`getVisibleRoles(row)` 返回前 5 个角色（`slice(0, 5)`），`getHiddenRoleCount(row)` 计算超出数量；超出时渲染「+N 个角色（共 M 个）」`el-popover`（`trigger="click"`），弹窗内列出全部角色（复用成员管理 `.perm-role-popover` / `.perm-role-popover-role` 全局样式，弹窗内容追加 `.role-popover-tags` flex-wrap 布局）；
4. **边界**：无角色用户显示 `--`；非平台用户类型保持原单角色标签展示；列宽 110 → 240。

## 3. 成员管理删除确认弹窗引导提示（projectUserManage.vue）

### 方案

在红底警示（`.member-delete-warning`）下方新增 `.member-delete-tip` 引导行：

> 如需仅删除某个特定角色，请前往「修改」中进行单条数据操作，不影响该成员的其他角色。

样式：`margin-top: 10px`、左对齐警示缩进、13px、`#86909c` 灰、1.5 行高，与红色警示形成主次层级，明确「全量删除」与「单条角色删除」的差异。

## 影响范围

| 维度 | 说明                                                                                                                                            |
| ---- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| 文件 | `authorityManagement/user.vue`（+385/-37）、`Project/projectUserManage.vue`（+13/-2）                                                           |
| 接口 | 无新增 / 变更                                                                                                                                   |
| 数据 | 无                                                                                                                                              |
| 安全 | 删除操作沿用既有权限控制与二次确认；catch 兜底不改变错误提示行为                                                                                |
| 风险 | 角色列行合并与既有账号列合并共用 `userSpanMethod`，需回归多角色用户各列合并边界；`perm-role-popover` 为跨组件复用类名，依赖成员管理全局样式存在 |

## 验证

- `npx prettier --write`（通过）
- `npx eslint`（0 error 0 warning）
- SFC 编译校验（`check-sfc.mjs`，通过）
- 手工自测路径见 proposal.md 验收标准
