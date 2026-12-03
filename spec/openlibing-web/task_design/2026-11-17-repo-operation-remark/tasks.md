# 代码仓不参与运营备注能力（前端）— 实现任务

> 依据：`proposal.md`、`design.md`
> 实现分支：`dev-chenning-20261130-repos`（`openlibing-web`，基线 `master`）

## 1. 主表单（`views/Repos/index.vue`）

- [ ] `formData` 新增 `operationRemark: ''`
- [ ] `FORM_FIELD_KEYS` 增加 `'operationRemark'`
- [ ] `openDialog('add')` 重置对象增加 `operationRemark: ''`
- [ ] `openDialog('edit')` 反显 `operationRemark`（`?? ''`）
- [ ] 新增 `operationRemarkFormRules` computed（开关为「否」时 `required` + `whitespace: true`，为「是」时无规则）
- [ ] 「是否参与运营」后新增备注表单项：`v-if` 开关为「否」、textarea、`maxlength=200`、`show-word-limit`、占位文案「请输入不参与运营备注」
- [ ] 新增 `watch(formData.isParticipateOperation)`：切「是」清空备注并 `clearValidate`
- [ ] `getSavePayload()` 收口 `operationRemark`（是→空串，否→`trim()` 值）

## 2. 列表列（`views/Repos/index.vue`）

- [ ] `allColumns` 在「是否参与运营」后新增 `{ group: '仓库配置', label: '不参与运营备注', prop: 'operationRemark' }`
- [ ] 表格在「是否参与运营」列后新增展示列：`show-overflow-tooltip`、空值 `--`
- [ ] 确认该列无 `ColumnFilter`、无 `sortable`，查询入参不变
- [ ] 合并 `newKeys` 自动补选新列后，把 `operationRemark` 写回 `repo_column_known_v3_<userId>` 基线
- [ ] 确认老用户本地列配置下新列默认展示、顺序正确；取消勾选后刷新保持取消

## 3. 批量编辑弹窗（`views/Repos/dialog/batchEditDialog.vue`）

- [ ] `schema` 新增「是否参与运营」单选字段（`isEditKey: isEditIsParticipateOperation`、`defaultValue: true`）
- [ ] `formValues` 初始化 `operationRemark: ''`
- [ ] `formRules` 新增 `operationRemark` 必填规则（`required` + `whitespace: true`）
- [ ] 开关表单项内条件渲染备注 textarea（仅开关为「否」时，同一 `form-item-wrap`；`maxlength=200`、`show-word-limit`、占位文案「请输入不参与运营备注」，与主表单同口径）
- [ ] `watch(selectedKeys)`：移除开关时清空备注并 `clearValidate`
- [ ] 新增 `watch(formValues.isParticipateOperation)`：切「是」清空备注并 `clearValidate`
- [ ] `confirm()` 增加未勾选开关时的「否且无备注」前置拦截与提示
- [ ] `confirm()` 勾选开关时补充 `repoDTO.operationRemark`（是→空串，否→`trim()` 值）；未勾选时不上送

## 4. 验证与交付

- [ ] `pnpm exec eslint` 检查改动文件
- [ ] `pnpm run check:type`（或等价类型检查命令）
- [ ] `pnpm run test:unit`（相关单测）
- [ ] 手工自测：新增/编辑/批量编辑/列表列四类场景（对照 `proposal.md` 验收标准）
- [ ] 提交 commit（`Co-authored-by: Trae <noreply@trae.ai>`、`Generated-by: DeepSeek-V4.1-Flash-1017`）
- [ ] 用户自测确认后创建业务 PR，补打 `ai-assisted` 标签，PR 描述用完整 URL 关联 Issue

## 5. 归档（Phase 5，用户触发）

- [ ] `openlibing-docs` 归档 `api.md`（接口说明）与 `archive.md`（实现与验收结论）
- [ ] 核对业务 Issue https://gitcode.com/openlibing/openlibing-coderepo/issues/301 状态与关联 PR
