# lt-project-12-2

## 需求背景

`lt-project-12-2` 是 `openlibing-web` 针对「管理中心-用户管理-平台用户」与「项目管理-成员管理」的交互体验整改分支，核心诉求来自缺陷单 [openlibing-framework#237](https://gitcode.com/openlibing/openlibing-framework/issues/237)：

- 平台用户删除确认使用 `ElMessageBox` 原生警告框，样式与成员管理删除确认弹窗不一致，缺少明确的「将移除角色」信息展示；
- 平台用户角色列展示不直观，多个角色平铺为多行表格，阅读成本高，长角色列表无法概览；
- 删除确认弹窗缺少「单条删除」引导，用户无法区分「删除成员（全量移除角色）」与「修改中删除单条角色」两种操作的差异。

## 功能描述

按提交分组：

### 1. 平台用户角色列改用角色标签样式（`4d9ffd445`）

- 「角色」列单元格由纯文本改为 `el-tag`（`effect="light"`）标签展示，蓝底蓝字（`--el-tag-*` CSS 变量），提升可读性；
- 跨行合并区间内只绘制首行分隔线，合并视觉更干净。

### 2. 平台用户删除二次确认弹窗样式对齐成员管理（`75ae16e23`）

- 平台用户列表删除确认由 `ElMessageBox.$alert` 原生警告框改为自定义 `el-dialog` 弹窗（`showDeleteConfirm` 状态驱动）；
- 弹窗结构对齐成员管理：红色警告图标 + 标题「确认删除平台用户？」、红底提示条（删除后不可恢复）、信息卡片（用户名 + 平台账号 + 将移除的角色标签列表）、「确定删除」（danger）/「取消」按钮；
- 删除成功关闭弹窗并刷新列表；单个角色删除路径仍保留原确认样式（不在本次范围）。

### 3. 平台用户删除 confirmDeleteUser 补兜底 catch（`9771633c5`）

- `confirmDeleteUser` 原 `try/finally` 无 `catch`：ApiClient 响应拦截器在业务码非 200 时 `throw`，会产生未处理的 Promise 拒绝；
- 新增兜底 `catch`（ApiClient 已 `enabledErrorMsg` 全局弹错，此处仅 `console.error` 记录），`deleteSubmitting` 仍在 `finally` 复位。

### 4. 平台用户角色列最多展示 5 项，超出部分弹窗显示（`03cf15e9c`）

- 角色列改为跨行合并展示该用户全部角色：`userSpanMethod` 将角色列纳入合并（`column.label === userGroupManage`），合并区间内仅首行渲染；
- 最多显示前 5 个角色标签，超出部分显示「+N 个角色（共 M 个）」按钮，点击 `el-popover` 弹出全部角色（复用成员管理 `.perm-role-popover` 全局样式）；
- 无角色用户显示 `--`；非平台用户类型保持单角色标签展示。

### 5. 成员管理删除确认弹窗补充单条删除引导提示（`27347e17d`）

- 在红底删除警示下方新增灰色引导行：「如需仅删除某个特定角色，请前往『修改』中进行单条数据操作，不影响该成员的其他角色。」

## 验收标准

- [ ] 平台用户删除：弹出样式化二次确认弹窗（用户名 / 平台账号 / 将移除角色列表），确定后删除并刷新列表；请求失败时无未处理的 Promise 拒绝
- [ ] 平台用户角色列：角色 ≤5 时单行展示全部角色标签；>5 时显示前 5 个 +「+N 个角色（共 M 个）」，点击弹出全部角色
- [ ] 多角色平台用户各账号列 / 操作列仍正确跨行合并；无角色用户显示 `--`
- [ ] 成员管理删除成员：红底警示下方显示单条删除引导提示，弹窗其余内容不受影响
- [ ] eslint / prettier / SFC 编译校验通过

## 影响范围

- 模块：`openlibing-web` 仓 `apps/web-openlibing/src` 前端代码
- 文件：2 个（`src/views/authorityManagement/user.vue`、`src/views/Project/projectUserManage.vue`），+392 / -39
- 接口：无新增后端接口；删除沿用 `deleteSystemUserByUserId` 等既有接口
- 数据：无数据模型 / 存储结构变化
- 安全：删除操作仍走既有权限控制与二次确认；`catch` 兜底不改变错误提示行为（ApiClient 仍全局弹错）
