# lt-project-12 — 实现任务

## 进度: 5/5 complete

- [x] Task 1: 修复发布评审页面切走后状态丢失，并修正反投毒结果页条数分页与「我的申请」筛选
  - Commit: `0243e76df`
- [x] Task 2: 账号类型新增 GitHub 标识，项目成员/平台用户列表展示 GitHub 用户名，用户看板筛选与列定义调整
  - Commit: `2868c6e8a`
- [x] Task 3: 修正反投毒申请人筛选语义、投毒明细跳转 PR 详情补 `projectId`、`CodeLine` 暴露 `formatTime`
  - Commit: `4a9adc45b`
- [x] Task 4: 修正用户看板 GitHub 账号列字段（`githubAccountLogin`）
  - Commit: `cc1edfda5`
- [x] Task 5: 项目管理相关操作统一使用 `hasOperationPermission` 判定，删除项目补充无权限提示
  - Commit: `10fba1f83`

## 提交清单

| Commit      | 类型 | 说明                                   |
| ----------- | ---- | -------------------------------------- |
| `0243e76df` | fix  | 发布评审保活 + 反投毒分页/筛选修正     |
| `2868c6e8a` | feat | GitHub 账号标识与用户/成员筛选优化     |
| `4a9adc45b` | fix  | 反投毒申请人筛选与 PR 详情 `projectId` |
| `cc1edfda5` | fix  | 用户看板 GitHub 账号列字段修正         |
| `10fba1f83` | fix  | 项目/成员操作权限前端生效              |

## 验证方式

- `pnpm lint`、`pnpm check:type`：pre-commit hooks（Prettier / ESLint）全部通过
- 手工验证：按 `proposal.md` 验收标准逐项验证社区切换后的按钮禁用与提示、GitHub 列展示、用户看板筛选与导出、反投毒分页与「我的申请」标签、发布评审保活
