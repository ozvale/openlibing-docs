# lt-project-12-2 任务清单

## 实现（已完成）

- [x] 平台用户角色列改用角色标签样式（`4d9ffd445`）
- [x] 平台用户删除二次确认弹窗由 `$alert` 改为自定义弹窗，样式对齐成员管理（`75ae16e23`）
- [x] `confirmDeleteUser` 补充兜底 `catch`，避免未处理的 Promise 拒绝（`9771633c5`）
- [x] 平台用户角色列跨行合并，最多展示 5 项，超出部分 popover 弹窗显示（`03cf15e9c`）
- [x] 成员管理删除确认弹窗补充单条删除引导提示（`27347e17d`）
- [x] prettier / eslint / SFC 编译校验通过

## 交付与验证

- [x] 提交并推送至 fork 仓 `liting_0916/openlibing-web` `lt-project-12-2`
- [ ] 用户自测确认：平台用户删除弹窗、角色列 ≤5 / >5 展示、成员管理删除引导提示
- [ ] PR 合入后生成 `archive.md`（Phase 5，用户触发）

## 关联

- Issue：https://gitcode.com/openlibing/openlibing-framework/issues/237
- 业务 PR：openlibing/openlibing-web #1059（已合并）、#1063
