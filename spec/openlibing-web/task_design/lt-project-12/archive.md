# lt-project-12 — 归档

## 关联

- 业务 Issue: https://gitcode.com/openlibing/openlibing-framework/issues/233
- 业务 PR: https://gitcode.com/openlibing/openlibing-web/pulls/989 （前 4 个 commit）
- 业务 PR: https://gitcode.com/openlibing/openlibing-web/pulls/1002 （权限修复 `10fba1f83`）
- docs PR: https://gitcode.com/openlibing/openlibing-docs/pulls/1575

## 交付历程

- commit `0243e76df`: fix(web): keep publish review alive and correct poisoning paging — 发布评审路由移除 `noKeepAlive`；反投毒结果页条数分页写回 `filterLine.pageSize`
- commit `2868c6e8a`: feat(web): add GitHub account identifier and refine user filters — 新增 GitHub 账号标识与相关列表列，用户看板筛选由绑定状态改为用户名
- commit `4a9adc45b`: fix(antiPoisoning): correct applicant filter and PR detail projectId — 「我的申请」传 `applicant=true`，详情跳转补 `projectId`，暴露 `formatTime`
- commit `cc1edfda5`: fix(userDashboard): correct GitHub account column field — GitHub 列字段改为 `githubAccountLogin`
- commit `10fba1f83`: fix(project): enforce operation permission on member/project actions — 项目与成员操作改用 `hasOperationPermission`，删除项目补充 `NoPermissionPopover`

## 用户自测反馈

- 权限修复一轮交付即通过，无返工。
- 前 4 个 commit 在分支上先行合入（PR !989），权限修复作为独立 PR（!1002）提交，保证缺陷修复可单独回溯。

## 最终验证

- 无项目管理权限社区：项目列表「编辑 / 成员管理 / 修改项目名称 / 删除项目」全部禁用并提示无权限 ✅
- 无成员管理权限：成员管理页「添加项目成员」禁用并提示无权限 ✅
- 有权限社区：上述操作恢复正常，请求可正常发出 ✅
- 项目成员管理、平台用户管理列表展示 GitHub 账号用户名；代码仓成员管理账号类型下拉不含 GitHub ✅
- 用户看板按用户名筛选与导出一致 ✅
- 反投毒结果页条数切换生效、「我的申请」只返回本人数据、明细跳转 PR 详情带出项目上下文 ✅

## 设计偏差与取舍

- 权限修复最初只覆盖「添加项目成员」，实际排查发现项目列表的编辑、成员管理、修改名称、删除四个入口同样只依赖 `canHandle`，按同一原则一并整改，未扩大后端改动范围。
- 成员管理页原「备注（未登录过本系统）」列信息量低且与账号列重复，随 GitHub 列新增一并移除，属为腾出列宽的取舍。

## 可复用经验

- 前端操作权限必须用 `appStore.hasOperationPermission(auth)`，不要用全局 `canHandle`：后者只看扁平的 `user.permissions`，社区切换后不会反映操作级与仓库级差异。
- 无权限入口的三件套是固定组合：`NoPermissionPopover(:has-permission)` + `:disabled="!权限"`，有权限时用 `el-tooltip` 包裹、无权限时去掉 tooltip，否则 tooltip 会被 popover 吞掉。
- 给共享常量（如 `MEMBER_TYPE_OPTIONS`）加枚举值时，优先用 `excludeProps` 这类黑名单参数做局部裁剪，比维护第二份白名单更不容易漏配。
- 列表页切换每页条数时，务必写回请求实际使用的筛选对象（`filterLine.pageSize`），直接改组件上的 `pageSize` 变量会出现「组件显示 20 条、请求仍是 10 条」的脱节。

## 归档日期

2026-12-15
