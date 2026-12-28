# Tag 组件 — 实现任务

## 进度: 9/9 complete

- [x] Task 1: 样式 token 与样式文件 — `.ob-tag-tokens()`（`src/styles/tokens/component.less`）、`src/styles/components/tag.less`（基础 / type × effect 配色 / closable 三态 / size / round / hit / 过渡 / a11y 媒体查询），并在 `src/styles/index.less` 引入；`.ob-compact-token-map()`（`src/styles/tokens/map.less`）补 tag 的 CSS 级紧凑密度重映射
- [x] Task 2: 组件类型与入口 — `src/components/tag/src/types.ts`、`src/components/tag/index.ts`（与 Button 入口同款写法 + 类型导出）
- [x] Task 3: 组件实现 — `src/components/tag/src/tag.vue`：props / emits、修饰类、关闭按钮（aria-label 取 locale）、Transition + EP 同款卸载兼容
- [x] Task 4: 全局注册、locale 与构建接线 — `src/index.ts` / `src/install.ts` 注册；`src/locale/*` 新增 `tag.close`（zh-CN「关闭此标签」/ en「Close」）；`package.json` exports；`rollup.config.mjs` / `build/build.mjs` / `build/verify-package.mjs` 补 tag；`pnpm check:api` 重新生成 `etc/openlibing-ui.api.md`
- [x] Task 5: 单元测试 — `tests/unit/tag.test.ts`（8 例）；`styles.test.ts` / `install.test.ts` 覆盖 tag
- [x] Task 6: 契约测试 + SSR — `tests/contract/tag.contract.test.ts`（5 例）对照 ElTag；`tests/ssr/render.test.ts` + `hydration.test.ts` 补 tag 用例
- [x] Task 7: 浏览器测试 — `tests/browser/tag.spec.ts`（4 例：视觉稿尺寸 / 密度与暗色主题 / 关闭交互 / reduced-motion）；`accessibility.spec.ts` 补 tag 页 axe 扫描；`layout.spec.ts` 导航图标数 5 → 6
- [x] Task 8: 文档与演示 — `playground/pages/TagPage.vue` + demos + `App.vue` 导航入口；README Tag 章节；`.changeset/add-tag-component.md`
- [x] Task 9: 验证 — `check:type` / eslint / stylelint / prettier / `vitest`（92 例）/ `build && verify:package` / `check:api` 全部通过；Playwright 17/18 通过，唯一失败的 Button 截图基线用例在 HEAD 上同样失败（既有环境差异，与本次改动无关）

## 待办（Phase 3 之后）

- [ ] 用户自测确认后 commit
- [ ] Phase 4：业务 PR（确认 Issue 关联方式、源分支 `feat-tooltip`——Tag 与 Tooltip 组件在该分支同批交付、`ai-assisted` 标签）
- [ ] Phase 5：docs PR 归档（`spec-openlibing-ui-tag-component`）
