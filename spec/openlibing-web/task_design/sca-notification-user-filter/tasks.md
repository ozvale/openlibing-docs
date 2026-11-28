# tasks: sca-notification-user-filter

## 实现步骤

- [ ] 1. `notificateInfors.vue`：将模块级常量 `combinationCondition` 重命名为 `baseCombinationCondition`（内容不变）。
- [ ] 2. 新增 `applyUserCondition()` / `reviewUserCondition()` 条件工厂与 `buildCombinationCondition(activeType)` 拼装函数（每次返回全新对象数组）。
- [ ] 3. `data()` 中改为 `combinationCondition: buildCombinationCondition(this.activeType)`。
- [ ] 4. 自检：confirm/history 页签含「审核人」、review 页签含「申请人」，placeholder 文案与需求一致；公共组件零改动。

## 验证步骤

- [ ] 5. 启动 dev server（`pnpm dev:ob`），进入 `/apps/sca/notification`：
  - [ ] 三页签筛选弹层条件项与 placeholder 逐项核对（confirm/history 为审核人，review 为申请人）。
  - [ ] 输入关键字搜索，DevTools 确认 `review/list` payload 携带 `applyUserLogin` / `reviewUserLogin`（与后端契约字段一致）。
  - [ ] 清空输入框、关闭条件 tag、点击重置三种方式后搜索，payload 不携带对应参数。
  - [ ] 回归：既有筛选条件过滤正常（2026-11-28 起消息Id 已移除，存量 4 个）；分页、全选、批量撤销/审核、复制审批链接等功能正常；页签切换条件不串扰。
- [ ] 6. `pnpm lint` / `pnpm check:type` 通过（改动文件范围确认 lint 可覆盖）。

## 交付物

- [ ] 业务代码 commit（openlibing-web，`feat(sca): ...`）。
- [ ] 与后端确认 `applyUserLogin` / `reviewUserLogin` 参数契约与匹配逻辑（已完成：对齐 ms_apply 分支 `728da1c7` / `3af854a7`，按 user_name 模糊匹配）。
- [ ] spec 文档归档（本目录，经 docs 仓 PR 提交）。
