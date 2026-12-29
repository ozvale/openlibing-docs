# tasks — 质量管理模块

## 第一阶段：模块脚手架

- [x] 1. 新增 `src/views/quality/quality-planning/quality-planning.vue` 页面（初版占位）
- [x] 2. 新增 `src/views/quality/quality-assessment/quality-assessment.vue` 占位页
- [x] 3. 新增 `src/router/routes/modules/quality.ts` 路由模块（独立整页路由，`/quality` 重定向 `/quality/planning`；tab 容器按后续 iframe 集成方案移除）
- [x] 4. 质量门禁：`npm run type-check` 通过

## 第二阶段：质量策划页面

- [x] 6. 新增 `src/types/quality-planning.ts`（里程碑/目录树类型）
- [x] 7. 新增 `src/api/quality/quality-planning.ts`（getMilestoneList / createMilestone / getPlanningDirectory / getPlanningData）
- [x] 8. 新增 `mock/quality-planning.mock.ts`（列表/新增内存态/目录树，gitignore 不提交）
- [x] 9. `milestone-panel.vue`：自绘横向里程碑时间轴（`overflow-x-auto` + `min-w-max`）+ 新增按钮
- [x] 10. `milestone-create-dialog.vue`：新增弹窗（名字必填，计划/实际完成时间选填）
- [x] 11. `planning-directory-panel.vue`：左侧目录树 + 右侧空态占位
- [x] 12. 质量门禁：`npm run type-check` 通过（占位交互无对应测试文件，跳过单测）

## 验证方式

1. `npm run type-check`
2. 用户自测：`npm run dev` 后访问 `/quality/planning`
   - 里程碑列表加载 mock 种子数据；新增弹窗空名字拦截；提交成功后列表刷新
   - 目录树展示四大分类；点击节点右侧空态文案切换
