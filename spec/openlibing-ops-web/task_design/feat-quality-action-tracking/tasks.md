# 措施跟踪前端实现步骤

- [x] 补充 `ActionTrackingItem` / `ActionTrackingSaveParams` 类型
- [x] 封装 `getPage` / `detail` / `update` / `sync` 四个接口
- [x] `PlanningField` 增加 `precision`，`action_tracking` 字段配置（措施必填、进展两位小数）
- [x] 共用表格组件支持 `hideCreate` / `hideDelete` 与可选 `create` / `remove`
- [x] 新增 `pages/action-tracking.vue`：分页列表、手动同步确认、编辑弹窗
- [x] `planning-pages.ts` 注册英文名与中文名映射
- [x] 补充页面注册、字段配置、CRUD 适配与同步按钮单测
- [ ] 本地联调后端 `172.192.168.137:8098` 验证同步与回写
- [ ] Phase 4 提交业务 PR 并打 `ai-assisted` 标签
- [ ] Phase 5 docs 归档 PR
